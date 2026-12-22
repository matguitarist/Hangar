# Hangar

> [Version française](README.fr.md)

Every game on your Apple silicon Mac in one native library: Mac games, and Windows games that run through CrossOver, Heroic, and other runners. Hangar finds them, launches them, tunes their settings, and keeps their saves and bottle configs safe.

**[Download Hangar](https://github.com/matguitarist/Hangar/releases/latest/download/Hangar.dmg)** · macOS 26 or later, Apple Silicon.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/library-dark.webp">
  <img src="docs/screenshots/library-light.webp" alt="Hangar game library showing Mac and Windows games across Steam, CrossOver, and Heroic">
</picture>

## What it does

- **Unified library:** automatically discovers Steam (Mac and Windows), CrossOver bottles, Heroic (Epic/GOG/Amazon), and native Mac apps, keeping playtime, covers, and settings even after a game is uninstalled.
- **Game tuning & compatibility:** shows AppleGamingWiki compatibility ratings (with age warnings for outdated reports and CodeWeavers links), PCGamingWiki details, and suggested graphics/sync settings learned from CrossOver and Wine notes.
- **Bottle snapshots & rollback:** saves bottle configs and registry state before applying changes or launching, so any tweak can be undone cleanly.
- **Save backups & locations:** finds save folders across Mac and Windows bottles, backs them up, and restores them.
- **Couch Mode:** full-screen TV interface driven by Xbox, PlayStation, Switch, or 8BitDo controllers.
- **Health, Storage & Export:** highlights issues that need attention, tracks disk usage to free space, shows weekly playtime and Steam achievements, and exports your library to another Mac.
- **English & French:** follows macOS or switches in Settings.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/game-page-dark.webp">
  <img src="docs/screenshots/game-page-light.webp" alt="Hangar game detail panel with compatibility information and launch options">
</picture>

What comes next is in [docs/STORIES.md](docs/STORIES.md).

## Build

```zsh
./build.sh --open     # builds with Swift 6, signs, and installs ~/Applications/Hangar.app
swift test --scratch-path ~/Library/Developer/Hangar/test-build
tools/selftest.sh
```

## License

GPL-3.0. See [LICENSE](LICENSE).
