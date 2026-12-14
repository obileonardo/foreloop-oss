## What and why

<!-- Summarize what changed and why. -->

Closes #

## Verification

- [ ] `cd pilot && make test` passes
- [ ] `python3 pilot/scripts/check-localizations.py` passes
- [ ] Tested in `Foreloop Test` (`make bundle SIGN_IDENTITY=-`) with disposable sample data
- [ ] Bug fixes include a regression test, or an explanation of why one is not practical

## Visual changes (delete if not applicable)

- [ ] Checked at `1440 x 900` and `1024 x 680` in affected layouts and Looks
- [ ] Keyboard focus, Escape dismissal, contrast (4.5:1+), and Reduce Motion still hold
- [ ] Screenshots use synthetic/disposable terminal content with no personal paths or tokens

## Safety and licensing

- [ ] No secrets, credentials, local paths, or `.foreloop/` / `.claude/` files committed
- [ ] Any new destructive or outward action requires explicit user approval
- [ ] Any new dependency or bundled asset is listed with its licence in `THIRD_PARTY_NOTICES.md`
- [ ] No em dashes (`U+2014`) in code, comments, UI copy, or docs

## Documentation

- [ ] Updated `README.md`, `SUPPORT.md`, or `docs/` if user-facing behavior or setup changed
