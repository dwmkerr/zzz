# Zzz

A macOS menu bar app that shows when your Mac will sleep, and makes it obvious when it won't.

![Zzz: set Sleep After 2 Hours and watch the countdown, switch to Never for a warning, then stay awake with the lid closed for a red alert](./docs/demo.svg)

- **Sleep After 1 / 2 / 4 hours or Never.** The menu bar counts down (`zzz 1h35`).
- **Stay Awake When Lid Closed.** Keep a closed MacBook running, for example as a server.
- **Warnings you can't miss.** Orange `⚠` for Never Sleep or lid-closed awake. Red when both are on, or the Mac is running hot.
- **Temperature and battery** in the menu, so you can check heat while the lid is shut.
- **Sleep at 10% Battery.** If Zzz is keeping the Mac awake, it lets it sleep before the battery runs out.
- **Event log** of lid open/close, sleep, wake and timers, with temperature and battery on each line.

## Install

Paste this into Claude Code, Codex or any coding agent:

```
Install Zzz from https://github.com/dwmkerr/zzz: clone it to a folder of your choice,
run `make install`, then ask me whether to also run `make sudoers` (it lets Zzz change
lid-closed sleep without a password prompt, and is needed for timers and low battery to
end lid-closed awake).
```

Or do it yourself (needs Xcode Command Line Tools: `xcode-select --install`):

```sh
git clone https://github.com/dwmkerr/zzz && cd zzz
make install     # builds Zzz.app, copies it to /Applications and starts it
make sudoers     # optional, see below
```

Or download `Zzz.zip` from [Releases](https://github.com/dwmkerr/zzz/releases), unzip it and drag `Zzz.app` to `/Applications`. If macOS says the app can't be checked, run `xattr -dr com.apple.quarantine /Applications/Zzz.app`.

## How It Works

| Menu bar | Meaning |
|---|---|
| dimmed `zzz` | Normal. macOS sleeps as usual. |
| `zzz 1h35` | Sleep After is set. The Mac stays awake until the timer ends. |
| `zzz` + orange `⚠` | Never Sleep, or lid-closed awake. |
| red `zzz` + red `!` | Never Sleep and lid-closed awake together, or running hot. |

**Sleep After** stops idle sleep, the same way `caffeinate` and KeepingYouAwake do. Click the ticked option again to go back to normal.

**Stay Awake When Lid Closed** runs `pmset -a disablesleep 1`. Nothing else can stop lid-closed sleep. This is a system-wide setting: it stays on after Zzz quits, and the Mac won't sleep at all while it's on. Zzz reads the real setting every 10 seconds, so the menu is correct even if something else changes it.

Changing that setting needs root. By default Zzz asks for your password each time. `make sudoers` adds `/etc/sudoers.d/zzz-pmset`, which allows only `pmset -a disablesleep 0` and `pmset -a disablesleep 1` without a password. You need it for a timer, or the 10% battery check, to turn lid-closed awake off while the lid is shut. `make unsudoers` removes it.

**Temperature** comes from the chip's own sensors through a private macOS API, because there is no public one. It may stop working in a future macOS.

**Log:** click the status line or choose Show Log… (`⌘L`). The log is at `~/Library/Logs/Zzz/zzz.log`:

```
2026-12-10 21:04:12  Sleep After set to 2 Hours · Chip 41°C · Battery 82%
2026-12-10 21:05:40  Lid closed · sleep after 1h58m · Chip 42°C · Battery 82%
2026-12-10 23:04:12  Timer expired · back to normal sleep · Chip 47°C · Battery 61%
2026-12-10 23:04:13  Mac going to sleep · Chip 47°C · Battery 61%
```

## Uninstall

```sh
make uninstall
make unsudoers
sudo pmset -a disablesleep 0   # only if lid-closed awake was left on
```

## Development

```sh
make             # list targets
make run         # build and launch from build/
make demo-svg    # re-render docs/demo.svg
```

All the code is in [`Sources/main.swift`](./Sources/main.swift). It builds with plain `swiftc`, so there's no Xcode project. Releases are cut by [release-please](https://github.com/googleapis/release-please) from [conventional commits](https://www.conventionalcommits.org/).

## License

MIT
