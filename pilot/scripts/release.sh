#!/bin/sh
# Builds a release of the daily app (D-011), the way docs/release-plan.md describes.
#
#   scripts/release.sh build TAG [PROFILE]     tests, an optimised build signed with the hardened runtime, a secure
#                                               timestamp and scripts/Foreloop.entitlements, local checks and a zip.
#                                               Nothing is uploaded; only the timestamp request reaches Apple.
#   scripts/release.sh notarize TAG [PROFILE]  the same, then the zip is uploaded to Apple's notary service with the
#                                               keychain profile PROFILE (default foreloop), the ticket is stapled,
#                                               Gatekeeper checks the app and a quarantined copy, and the zip gets a
#                                               SHA-256 file.
#
# Run through `make release-build TAG=v0.1.0` or `make release TAG=v0.1.0`. Everything lands in build/release/TAG/.
# Nothing is published: no git tag is made or pushed and no release is created.
set -eu

mode=${1:-}
tag=${2:-}
profile=${3:-foreloop}

fail() {
    echo "release: $*" >&2
    exit 1
}

case "$mode" in
    build | notarize) ;;
    *) fail "the mode must be build or notarize" ;;
esac
case "$tag" in
    v[0-9]*.[0-9]*.[0-9]*) ;;
    *) fail "TAG must look like v0.1.0 (got '$tag'): make release-build TAG=v0.1.0" ;;
esac
case "$tag" in
    *[!A-Za-z0-9.-]*) fail "TAG may hold only letters, digits, dots and hyphens (got '$tag')" ;;
esac

cd "$(dirname "$0")/.."
version=${tag#v}
version=${version%%-*}
# A short release branch can have fewer commits than the previous daily build.
build_number=${BUILD_NUMBER:-$(git rev-list --count HEAD)}
case "$build_number" in
    0*|*[!0-9]*) fail "BUILD_NUMBER must be a positive integer without a leading zero" ;;
esac
commit=$(git rev-parse --short HEAD)
out="build/release/$tag"
app="$out/Foreloop.app"
zip="$out/Foreloop-$tag.zip"

if [ -n "$(git status --porcelain)" ]; then
    echo "release: note: the working tree has uncommitted changes; this build is not exactly $commit." >&2
fi

echo "== Foreloop $tag ($version, build $build_number, $commit) into $out"
rm -rf "build/release/$tag"
mkdir -p "$out"

echo "== Tests"
make test

echo "== Optimised build, signed for notarising"
make bundle CONFIG=release VARIANT=daily HARDENED=1 APP_BUNDLE="$app" VERSION="$version" BUILD_NUMBER="$build_number"

[ -f "$app/Contents/Resources/LICENSE" ] || fail "the app bundle is missing Contents/Resources/LICENSE"
[ -f "$app/Contents/Resources/THIRD_PARTY_NOTICES.md" ] || fail "the app bundle is missing Contents/Resources/THIRD_PARTY_NOTICES.md"

echo "== Checking the signature"
codesign --verify --deep --strict --verbose=2 "$app"
details=$(codesign --display --verbose=4 "$app" 2>&1)
echo "$details" | grep -q 'flags=.*runtime' || fail "the app is not signed with the hardened runtime"
echo "$details" | grep -q '^Timestamp=' || fail "the signature has no secure timestamp"
echo "$details" | grep -q '^Authority=Developer ID Application: ' || fail "the app is not signed with a Developer ID Application identity"
entitlements=$(codesign --display --entitlements - --xml "$app" 2>/dev/null)
echo "$entitlements" | grep -q 'com.apple.security.get-task-allow' && fail "the app carries get-task-allow, which notarising refuses"
echo "$entitlements" | grep -q 'com.apple.security.device.audio-input' || fail "the app lacks the microphone entitlement agent voice needs"
other=$(echo "$entitlements" | grep -o '<key>[^<]*</key>' | grep -v -x '<key>com.apple.security.device.audio-input</key>' || true)
[ -z "$other" ] || fail "the app carries entitlements beyond scripts/Foreloop.entitlements: $other"
echo "Signed by Developer ID with the hardened runtime and a secure timestamp; entitlements: microphone only."

ditto -c -k --keepParent "$app" "$zip"

if [ "$mode" = build ]; then
    echo "== Built $app and $zip. Nothing was uploaded."
    echo "To notarise: make release TAG=$tag (uploads the zip to Apple's notary service)."
    exit 0
fi

echo "== Notarising with keychain profile '$profile' (uploads $zip to Apple)"
if ! xcrun notarytool submit "$zip" --keychain-profile "$profile" --wait --output-format json >"$out/notary-submit.json"; then
    cat "$out/notary-submit.json" >&2 || true
    cat >&2 <<EOF
release: notarising failed. If the profile is missing, store the notary login once (see docs/release-plan.md):
  xcrun notarytool store-credentials $profile --apple-id <your Apple ID> --team-id <your team ID>
It asks for an app-specific password, made at account.apple.com under Sign-In and Security.
EOF
    exit 1
fi
status=$(plutil -extract status raw -o - "$out/notary-submit.json")
submission=$(plutil -extract id raw -o - "$out/notary-submit.json")
xcrun notarytool log "$submission" --keychain-profile "$profile" "$out/notary-log.json" || true
[ "$status" = Accepted ] || fail "Apple's notary service answered '$status' for submission $submission; see $out/notary-log.json"
echo "Accepted (submission $submission)."

echo "== Stapling the ticket"
xcrun stapler staple "$app"
xcrun stapler validate "$app"
rm -f "$zip"
ditto -c -k --keepParent "$app" "$zip"

echo "== Gatekeeper"
spctl --assess --type execute --verbose=4 "$app" 2>&1 | tee "$out/gatekeeper.txt"
grep -q 'source=Notarized Developer ID' "$out/gatekeeper.txt" || fail "Gatekeeper did not accept the app as notarised"

# The same check on a copy marked as downloaded, as anyone receiving the zip gets it.
quarantined="$out/quarantine-check"
mkdir -p "$quarantined"
ditto -x -k "$zip" "$quarantined"
xattr -w com.apple.quarantine "0081;$(printf '%x' "$(date +%s)");Safari;" "$quarantined/Foreloop.app"
spctl --assess --type execute --verbose=4 "$quarantined/Foreloop.app" 2>&1 | tee "$out/gatekeeper-quarantined.txt"
grep -q 'source=Notarized Developer ID' "$out/gatekeeper-quarantined.txt" ||
    fail "Gatekeeper did not accept the quarantined copy as notarised"

(cd "$out" && shasum -a 256 "Foreloop-$tag.zip" >"Foreloop-$tag.zip.sha256")
echo "== Done: $zip, notarised, stapled, accepted by Gatekeeper."
cat "$out/Foreloop-$tag.zip.sha256"
echo "Nothing was published."
