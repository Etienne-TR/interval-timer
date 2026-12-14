# Minuteur fractionné

Petit minuteur d'intervalles en QML (Qt 6) : alterne un temps de travail et un
temps de récupération, avec un anneau de progression et un signal sonore au
début de chaque phase.

- Une séance est une suite de blocs, chacun avec son nom, son nombre de
  répétitions (1 à 99), sa préparation initiale (en secondes, jouée une seule
  fois avant la première répétition ; 0 : aucune) et sa liste d'étapes. Un clic sur l'en-tête d'un
  bloc ou sur une étape ouvre son édition (un appui prolongé les soulève
  pour les glisser) ; « Ajouter une
  étape » et « Ajouter des blocs » en créent ; une étape se déplace dans son
  bloc en glissant sa ligne, un bloc dans la séance en glissant son en-tête.
- Étape : libellé, type (préparation, travail, récupération),
  durée. La couleur (pastille devant le libellé) et le son dépendent du type. Une étape de préparation de la
  liste est jouée à chaque répétition (à la différence de la préparation
  initiale du bloc). Une étape à 0:00 est sautée.
- La dernière séance est reprise au lancement.
- Blocs gardés : un nouveau bloc est gardé dès sa création, puis suit
  d'office les modifications faites à ce bloc et à ses étapes (un nouveau
  nom le renomme). « Dupliquer le bloc » (dans l'édition du bloc) en place une copie
  gardée à sa suite, sans toucher à l'original. « Retirer de la séance » ne
  touche pas aux blocs gardés. « Ajouter des blocs » propose ceux-ci, avec
  « Créer un bloc » en bas : un clic en sélectionne un ou
  plusieurs, « Ajouter » (en bas) les met dans la séance ; la corbeille (au survol), en retire
  un (effective à la fermeture de la fenêtre ;
  « Annuler » d'ici là). Les blocs des anciennes séances enregistrées sont repris.
- Fenêtre large (≥ 760 px) : minuteur à gauche, blocs à droite ; fenêtre
  étroite : l'un au-dessus de l'autre.
- Grand anneau : l'étape en cours, son temps restant et l'étape suivante
  (son nom seul, en gris et plus petit). Sous les boutons, la séance en une
  barre : une pastille par répétition, bout à bout d'un bloc au suivant,
  de largeur proportionnelle à sa durée (pleine une fois jouée, elle se
  remplit pendant la répétition en cours), et le temps restant de la séance
  au bout. La préparation initiale d'un bloc y reste un vide.
- Interface aux couleurs du thème du système (palette Qt, par exemple celle
  de Noctalia via kdeglobals) : neutres tirées du fond et du texte, accent
  pour les boutons principaux. Les couleurs des types d'étape, elles, ne
  suivent pas le thème : fixes par défaut, réglables dans « Couleurs ».
- Volume (bips et voix) : au survol du haut-parleur, un curseur vertical ;
  la molette sur le picto règle aussi. Un clic sur le picto coupe les bips.
- Pictos en haut à droite du minuteur : bips, annonce vocale, couleurs
  (engrenage : une palette au choix parmi trois (vive, douce, profonde), puis la couleur de chaque
  type parmi les siennes, une couleur déjà prise étant échangée).
- Annonce vocale hors ligne (Piper, voix française « siwis ») : la
  répétition, puis le libellé de chaque étape ; toutes les 10 s, le temps
  restant de l'étape (« 1 minute 30 », puis dans la dernière minute
  « trente »), puis à dix secondes l'étape suivante (« Récupération dans
  dix ») et le décompte « neuf … un ». Les phrases sont synthétisées à
  l'avance et gardées dans `~/.cache/interval-timer/voice`.
- Glisser sur la couronne du grand anneau règle le temps restant de
  l'étape (au survol, la partie qui serait ajoutée est estompée, celle qui
  serait retirée grisée ; jusqu'au bout, l'étape est finie). Avant le
  départ, ce geste comme « Étape suivante » met la séance en place, en
  pause : on choisit ainsi où commencer. En pause, bip et annonce de
  l'étape attendent la lecture.
- Lecture / pause et remise à zéro (raccourcis : `Espace`, `R`, `Ctrl+Q`), étape suivante (`N` ou `→`).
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
