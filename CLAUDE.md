# Zzz

macOS menu bar app. Single file: `Sources/main.swift`, built with `swiftc` via the Makefile (no Xcode project).

- `make run` builds and launches; `make install` puts it in /Applications.
- After UI changes that the README animation shows, update `docs/demo/render.py` and run `make demo-svg`; CI fails if `docs/demo.svg` is stale.
- Commits use conventional commit format; release-please cuts releases and bumps the version in `Info.plist`.
- Lid-closed sleep is `pmset disablesleep`, a system-wide setting that needs root. Never leave it changed during testing.
