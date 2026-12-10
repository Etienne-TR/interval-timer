# Minuteur fractionné

Petit minuteur d'intervalles en QML (Qt 6) : alterne un temps de travail et un
temps de récupération, avec un anneau de progression et un signal sonore au
début de chaque phase.

- Délai de préparation joué une fois, puis N répétitions travail /
  récupération (0 = sans fin), et un signal de fin de séance.
- Lecture / pause et remise à zéro (raccourcis : `Espace`, `R`, `Ctrl+Q`).
- Durées réglables de 0:05 à 60:00 (par pas de 5 s, ou saisie `m:ss`),
  gardées dans `~/.config/interval-timer.ini`.
- Le temps restant est calculé depuis l'heure de fin : pas de dérive, même
  fenêtre cachée.

## Essayer

```bash
nix run github:Etienne-TR/interval-timer
```

## Installer (flake)

```nix
inputs.interval-timer = {
  url = "github:Etienne-TR/interval-timer";
  inputs.nixpkgs.follows = "nixpkgs";
};

# Home Manager
home.packages = [ inputs.interval-timer.packages.${pkgs.stdenv.hostPlatform.system}.default ];
```

## Structure

- `qml/main.qml` : toute l'interface et la logique.
- `src/main.cpp` : lanceur minimal (donne l'app_id `interval-timer` à la fenêtre).
- `package.nix` : construction ; les deux bips sont synthétisés avec `sox`.

## Développer

Depuis le dépôt local :

```bash
nix run .#dev
```

L'interface est chargée depuis `qml/` et la fenêtre se recharge à chaque
enregistrement d'un fichier `.qml` (l'état du minuteur repart de zéro). Les
modifications de `src/main.cpp`, de `package.nix` ou des sons demandent de
relancer la commande.

Licence MIT.
