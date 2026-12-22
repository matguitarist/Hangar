# Hangar

> [English version](README.md)

Tous les jeux de votre Mac Apple Silicon dans une seule bibliothèque native : jeux Mac et jeux Windows lancés avec CrossOver, Heroic et d’autres lanceurs. Hangar les trouve, les lance, ajuste leurs réglages et protège leurs sauvegardes et bouteilles.

**[Télécharger Hangar](https://github.com/matguitarist/Hangar/releases/latest/download/Hangar.dmg)** · macOS 26 ou plus récent, Apple Silicon.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/library-dark.webp">
  <img src="docs/screenshots/library-light.webp" alt="Bibliothèque Hangar présentant des jeux Mac et Windows de Steam, CrossOver et Heroic">
</picture>

## Ce qu’il fait

- **Bibliothèque unifiée :** repère automatiquement Steam (Mac et Windows), les bouteilles CrossOver, Heroic (Epic/GOG/Amazon) et les apps Mac natives, tout en conservant le temps de jeu, les jaquettes et les réglages après une désinstallation.
- **Réglages et compatibilité :** affiche les fiches AppleGamingWiki (avec avertissement sur les rapports anciens et liens CodeWeavers), les infos PCGamingWiki et des suggestions de réglages graphiques et de synchronisation.
- **Instantanés de bouteille :** enregistre la configuration et le registre de la bouteille avant chaque changement ou lancement pour revenir en arrière proprement.
- **Sauvegardes de jeu :** localise, sauvegarde et restaure les dossiers de sauvegardes dans les apps Mac et les bouteilles Windows.
- **Mode Salon :** interface plein écran pour téléviseur pilotée aux manettes Xbox, PlayStation, Switch ou 8BitDo.
- **Santé, Stockage et Exportation :** signale ce qui demande votre attention, libère de l’espace disque, suit le temps de jeu par semaine et les succès Steam, et exporte la bibliothèque vers un autre Mac.
- **Français et anglais :** suit macOS ou se choisit dans les Réglages.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/game-page-dark.webp">
  <img src="docs/screenshots/game-page-light.webp" alt="Panneau de détails d’un jeu dans Hangar avec compatibilité et options de lancement">
</picture>

La suite est dans [docs/STORIES.md](docs/STORIES.md).

## Compiler

```zsh
./build.sh --open     # compile avec Swift 6, signe et installe ~/Applications/Hangar.app
swift test --scratch-path ~/Library/Developer/Hangar/test-build
tools/selftest.sh
```

## Licence

GPL-3.0. Voir [LICENSE](LICENSE).
