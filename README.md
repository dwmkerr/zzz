# Zzz

A macOS menu bar app that shows when your Mac will sleep and warns you when it won't.

![Zzz: set Sleep After 2 Hours and watch the countdown, switch to Never for a warning, then stay awake with the lid closed for a red alert](./docs/demo.svg)

## Install

Paste this into Claude Code, Codex or any coding agent:

```
Install https://github.com/dwmkerr/zzz
```

## Development

Building needs the Xcode Command Line Tools (`xcode-select --install`).

```sh
git clone https://github.com/dwmkerr/zzz && cd zzz
make install     # build, copy to /Applications and start
make sudoers     # optional: change lid-closed sleep without a password prompt
make             # list all targets
```

Stay Awake When Lid Closed runs `pmset -a disablesleep 1`, which needs root. Without `make sudoers` Zzz asks for your password each time, and timers or low battery can't turn it off while the lid is shut.

The log is at `~/Library/Logs/Zzz/zzz.log`. To uninstall, run `make uninstall unsudoers`.

## License

MIT
