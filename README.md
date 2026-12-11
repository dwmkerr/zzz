# Zzz

A macOS menu bar app that shows when your Mac will sleep and warns you when it won't.

![Zzz: set Sleep After 2 Hours and watch the countdown, switch to Never for a warning, then stay awake with the lid closed for a red alert](./docs/demo.svg)

## Install

```sh
brew install --cask dwmkerr/tools/zzz
```

Stay Awake When Lid Closed needs root. To change it without a password, allow Zzz in System Settings > General > Login Items & Extensions. Until then Zzz asks for your password each time.

The log is at `~/Library/Logs/Zzz/zzz.log`.

## Development

Building needs the Xcode Command Line Tools (`xcode-select --install`).

```sh
git clone https://github.com/dwmkerr/zzz && cd zzz
make install     # build, copy to /Applications and start
make sudoers     # optional: change lid-closed sleep without a password prompt
make             # list all targets
```

A local build is ad-hoc signed, so its lid helper stays off and `make sudoers` replaces it. To test the helper, sign with your own certificate: `make install CODESIGN_IDENTITY="Apple Development: ..."`.

To uninstall, run `make uninstall unsudoers`.

## License

MIT
