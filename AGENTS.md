# Zzz

macOS menu bar app. Single file: `app/main.swift`, built with `swiftc` via the Makefile (no Xcode project).

## Installing for a user

When asked to install Zzz:

1. Check `xcode-select -p` succeeds. If not, ask the user to run `xcode-select --install` and wait.
2. Clone the repo and run `make install`.
3. Ask whether to run `make sudoers`. It adds `/etc/sudoers.d/zzz-pmset` so Zzz can switch lid-closed sleep without a password, which timers and the low battery check need when the lid is shut. It asks for sudo once.

## Developing

- `make run` builds and launches; `make install` puts it in /Applications.
- After UI changes that the README animation shows, update `docs/demo/render.py` and run `make demo-svg`. CI fails if `docs/demo.svg` is stale.
- Commits use conventional commit format; release-please cuts releases and bumps the version in `app/Info.plist`.
- Lid-closed sleep is `pmset disablesleep`, a system-wide setting that needs root. Never leave it changed during testing.
