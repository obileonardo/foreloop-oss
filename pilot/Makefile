.PHONY: test build bundle run probe release-build release clean

BUILD_DIR := .build
CACHE_DIR := .build/spm-cache
APP_BUNDLE ?= build/ForeloopPilot.app
PROBE_DIR ?= $(CURDIR)/build/probe
PROBE_FLAGS ?=
# test (default): "Foreloop Test", its own bundle ID and data folder. daily: the build installed for real use.
VARIANT ?= test
# Signing (D-049). auto (default): the first Developer ID Application identity in the keychain, looked up at build
# time, so macOS privacy permissions survive rebuilds; ad hoc, with a warning, when there is none. - signs ad hoc.
# Any other value is passed to codesign as the identity.
SIGN_IDENTITY ?= auto
# debug (default) or release: the Swift build configuration bundled.
CONFIG ?= debug
# 1: sign with the hardened runtime, a secure timestamp and scripts/Foreloop.entitlements, as notarising needs (D-011).
# Needs a Developer ID identity and the network (the timestamp comes from Apple). 0 (default): local signing (D-049).
HARDENED ?= 0
# When set, the bundle's CFBundleShortVersionString, CFBundleVersion, and update channel/repository.
VERSION ?=
BUILD_NUMBER ?=
UPDATE_CHANNEL ?=
UPDATE_REPO ?=
# The notary login stored in the keychain with `xcrun notarytool store-credentials` (see docs/release-plan.md).
NOTARY_PROFILE ?= foreloop

test:
	swift test --cache-path "$(CACHE_DIR)" --scratch-path "$(BUILD_DIR)"

build:
	swift build -c $(CONFIG) --cache-path "$(CACHE_DIR)" --scratch-path "$(BUILD_DIR)"

bundle: build
	@BIN_DIR=$$(swift build -c $(CONFIG) --show-bin-path --cache-path "$(CACHE_DIR)" --scratch-path "$(BUILD_DIR)"); \
	rm -rf "$(APP_BUNDLE)"; \
	mkdir -p "$(APP_BUNDLE)/Contents/MacOS" "$(APP_BUNDLE)/Contents/Resources"; \
	cp "$$BIN_DIR/ForeloopPilot" "$(APP_BUNDLE)/Contents/MacOS/ForeloopPilot"; \
	if [ "$(CONFIG)" = release ]; then \
		SYMBOLS="$$BIN_DIR/ForeloopPilot.dSYM"; BINARY="$(APP_BUNDLE)/Contents/MacOS/ForeloopPilot"; \
		ID=$$(dwarfdump --uuid "$$BINARY" | awk '{ print $$2 }'); \
		if [ -n "$$ID" ] && dwarfdump --uuid "$$SYMBOLS" 2>/dev/null | grep -q "$$ID"; then \
			ditto "$$SYMBOLS" "$(APP_BUNDLE).dSYM" && strip -x "$$BINARY" 2>/dev/null || exit 1; \
			echo "Symbols for crash reports: $(APP_BUNDLE).dSYM"; \
		else \
			echo "No matching symbols file, so the symbols stay in the app."; \
		fi; \
		python3 scripts/check-release-paths.py "$$BINARY" || exit 1; \
	fi; \
	for bundle in "$$BIN_DIR"/*.bundle; do \
		if [ -d "$$bundle" ]; then cp -R "$$bundle" "$(APP_BUNDLE)/Contents/Resources/"; fi; \
	done; \
	cp -R Localization/*.lproj "$(APP_BUNDLE)/Contents/Resources/"; \
	cp scripts/Info.plist "$(APP_BUNDLE)/Contents/Info.plist"; \
	cp scripts/AppIcon.icns "$(APP_BUNDLE)/Contents/Resources/AppIcon.icns"; \
	cp ../LICENSE "$(APP_BUNDLE)/Contents/Resources/LICENSE"; \
	cp ../THIRD_PARTY_NOTICES.md "$(APP_BUNDLE)/Contents/Resources/THIRD_PARTY_NOTICES.md"; \
	case "$(VARIANT)" in \
		daily) /usr/libexec/PlistBuddy -c "Add :ForeloopBuildVariant string daily" "$(APP_BUNDLE)/Contents/Info.plist" ;; \
		test) /usr/libexec/PlistBuddy -c "Add :ForeloopBuildVariant string test" \
			-c "Set :CFBundleIdentifier com.elvisobi.foreloop.pilot.test" \
			-c "Set :CFBundleName Foreloop Test" -c "Set :CFBundleDisplayName Foreloop Test" \
			"$(APP_BUNDLE)/Contents/Info.plist" ;; \
		*) echo "VARIANT must be test or daily"; exit 2 ;; \
	esac; \
	if [ -n "$(VERSION)" ]; then \
		/usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $(VERSION)" "$(APP_BUNDLE)/Contents/Info.plist"; \
	fi; \
	if [ -n "$(BUILD_NUMBER)" ]; then \
		/usr/libexec/PlistBuddy -c "Set :CFBundleVersion $(BUILD_NUMBER)" "$(APP_BUNDLE)/Contents/Info.plist"; \
	fi; \
	if [ -n "$(UPDATE_CHANNEL)" ]; then \
		/usr/libexec/PlistBuddy -c "Set :ForeloopUpdateChannel $(UPDATE_CHANNEL)" "$(APP_BUNDLE)/Contents/Info.plist" 2>/dev/null || \
			/usr/libexec/PlistBuddy -c "Add :ForeloopUpdateChannel string $(UPDATE_CHANNEL)" "$(APP_BUNDLE)/Contents/Info.plist"; \
	fi; \
	if [ -n "$(UPDATE_REPO)" ]; then \
		/usr/libexec/PlistBuddy -c "Set :ForeloopUpdateRepository $(UPDATE_REPO)" "$(APP_BUNDLE)/Contents/Info.plist" 2>/dev/null || \
			/usr/libexec/PlistBuddy -c "Add :ForeloopUpdateRepository string $(UPDATE_REPO)" "$(APP_BUNDLE)/Contents/Info.plist"; \
	fi; \
	if [ "$(SIGN_IDENTITY)" = auto ]; then \
		IDENTITY=$$(security find-identity -v -p codesigning 2>/dev/null | awk '/"Developer ID Application: / { print $$2; exit }'); \
	else \
		IDENTITY="$(SIGN_IDENTITY)"; \
	fi; \
	if [ "$(HARDENED)" = 1 ] && { [ -z "$$IDENTITY" ] || [ "$$IDENTITY" = - ]; }; then \
		echo "HARDENED=1 needs a Developer ID Application identity in the keychain."; exit 1; \
	fi; \
	if [ -z "$$IDENTITY" ] || [ "$$IDENTITY" = - ]; then \
		if [ "$(SIGN_IDENTITY)" != - ]; then \
			echo "No Developer ID Application identity in the keychain: signing ad hoc."; \
			echo "macOS privacy permissions granted to this build will not carry over to the next one."; \
		fi; \
		codesign --force --deep --sign - "$(APP_BUNDLE)"; \
	elif [ "$(HARDENED)" = 1 ]; then \
		echo "Signing with the keychain's Developer ID Application identity, hardened runtime and a secure timestamp."; \
		codesign --force --deep --options runtime --timestamp --entitlements scripts/Foreloop.entitlements \
			--sign "$$IDENTITY" "$(APP_BUNDLE)" || { echo "Signing failed (the timestamp needs the network)."; exit 1; }; \
	else \
		echo "Signing with the keychain's Developer ID Application identity."; \
		codesign --force --deep --timestamp=none --sign "$$IDENTITY" "$(APP_BUNDLE)" || { \
			echo "Signing failed. To build ad hoc instead: make bundle SIGN_IDENTITY=-"; exit 1; }; \
	fi

run: bundle
	open "$(APP_BUNDLE)"

probe: bundle
	@mkdir -p "$(PROBE_DIR)"
	"$(APP_BUNDLE)/Contents/MacOS/ForeloopPilot" --probe-dir "$(PROBE_DIR)" $(PROBE_FLAGS)

# A release of the daily app in build/release/$(TAG)/, built, signed and checked on this Mac; nothing is uploaded.
release-build:
	@scripts/release.sh build "$(TAG)" "$(NOTARY_PROFILE)"

# release-build, then notarised by Apple (the zip is uploaded), stapled, checked by Gatekeeper and checksummed.
# Publishes nothing: no git tag, no GitHub release.
release:
	@scripts/release.sh notarize "$(TAG)" "$(NOTARY_PROFILE)"

clean:
	rm -rf build "$(BUILD_DIR)"
