# Zzz

macOS menu bar app built with `swiftc` via the Makefile (no Xcode project):

- `app/main.swift`: the app.
- `app/helper/main.swift`: ZzzHelper, a root launchd daemon that runs `pmset -a disablesleep` for Zzz over XPC. Registered with `SMAppService` and approved by the user in Login Items.
- `app/shared.swift`: code both binaries compile in, such as the XPC protocol and signing checks.

## Installing for a user

When asked to install Zzz, run `brew install --cask dwmkerr/tools/zzz`. Zzz turns on Launch at Login itself, and asks for Login Items approval the first time lid-closed awake is turned on.

## Developing

- `make run` builds and launches; `make install` puts it in /Applications.
- After UI changes that the README animation shows, update `docs/demo/render.py` and run `make demo-svg`. CI fails if `docs/demo.svg` is stale.
- Commits use conventional commit format; release-please cuts releases and bumps the version in `app/Info.plist`.
- Lid-closed sleep is `pmset disablesleep`, a system-wide setting that needs root. Never leave it changed during testing.
- The helper registers the first time lid-closed awake is turned on, only from a signed build in /Applications, and it only accepts calls from `com.dwmkerr.zzz` signed by its own team. Ad-hoc builds fall back to `make sudoers`, then a password prompt.
- Releases are signed and notarised in CI, and the `brew` job pushes `.github/cask.rb.tmpl` to the dwmkerr/homebrew-tools tap.
