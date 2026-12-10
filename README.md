# Minuteur fractionné

Petit minuteur d'intervalles en QML (Qt 6) : alterne un temps de travail et un
temps de récupération, avec un anneau de progression et un signal sonore au
début de chaque phase.

- Une séance est une suite de blocs, chacun avec son nom, son nombre de
  répétitions (0 = sans fin) et sa liste d'étapes. Un clic sur l'en-tête d'un
  bloc ou sur une étape ouvre son édition ; « Ajouter une étape » et
  « Ajouter un bloc » en créent ; la poignée à gauche d'une étape la déplace
  par glisser-déposer dans son bloc.
- Étape : libellé, type (préparation, travail, transition, récupération),
  durée. La couleur et le son dépendent du type. La préparation n'est jouée
  qu'à la première répétition de son bloc ; la séance s'arrête sur son
  dernier temps de travail. Une étape à 0:00 est sautée.
- Temps écoulé, temps total de la séance et barre de progression ;
  compteur des répétitions faites du bloc en cours ; signal de fin.
- Annonce vocale hors ligne (Piper, voix française « siwis ») : la
  répétition, puis le libellé et la durée de chaque étape. Les phrases sont
  synthétisées à l'avance et gardées dans `~/.cache/interval-timer/voice`.
- Lecture / pause et remise à zéro (raccourcis : `Espace`, `R`, `Ctrl+Q`).
- Durées réglables de 0:00 à 60:00 (par pas de 5 s, ou saisie `m:ss`),
  gardées dans `~/.config/interval-timer.ini` (les anciens réglages sont
  repris dans un bloc « Circuit » au premier lancement).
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
./dev.sh
```

L'interface est chargée depuis `qml/` et la fenêtre se recharge à chaque
enregistrement d'un fichier `.qml` (l'état du minuteur repart de zéro). Les
modifications de `src/`, `CMakeLists.txt`, `package.nix` ou `flake.nix`
déclenchent une reconstruction puis une relance de l'app (si elle échoue,
l'app actuelle continue). Fermer la fenêtre arrête tout.

Lancé sans terminal (depuis un lanceur `.desktop` qui pointe sur `dev.sh`),
la sortie va dans `~/.local/state/interval-timer/dev.log`.

`nix run .#dev` donne seulement le rechargement du QML, sans reconstruction.

Licence MIT.
