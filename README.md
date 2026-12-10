# Minuteur fractionné

Petit minuteur d'intervalles en QML (Qt 6) : alterne un temps de travail et un
temps de récupération, avec un anneau de progression et un signal sonore au
début de chaque phase.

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

Pour itérer sur le QML sans reconstruire :
`INTERVAL_TIMER_QML_DIR=$PWD/qml ./result/bin/interval-timer`
(les `.wav` ne sont alors pas trouvés, copier ceux de `result/share/interval-timer`).

Licence MIT.
