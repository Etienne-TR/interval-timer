#!/usr/bin/env bash
# Minuteur en mode développement, à côté de la version installée :
# - le QML est lu dans qml/ et la fenêtre rechargée à chaque modification ;
# - le lanceur C++ et le paquet (src/, CMakeLists.txt, package.nix,
#   flake.nix) sont reconstruits dès qu'ils changent, et l'app relancée avec
#   eux (si la construction échoue, l'ancienne continue et l'erreur va dans
#   le journal).
# Fermer la fenêtre arrête tout. Lancé sans terminal (lanceur), sortie dans
# ~/.local/state/interval-timer/dev.log.
set -euo pipefail
cd "$(dirname "$(readlink -f "$0")")"
state="${XDG_STATE_HOME:-$HOME/.local/state}/interval-timer"
mkdir -p "$state"
if [ ! -t 1 ]; then
  exec >"$state/dev.log" 2>&1
fi

# Même nixpkgs (donc même Qt) que la config installée, s'il est trouvé :
# pas de second Qt à télécharger, et le thème de la session se charge.
lock="${NIXOS_CONFIG_FLAKE:-$HOME/.config/nixos/etienne-flake}/flake.lock"
override=(--no-write-lock-file)
rev=""
if rev=$(jq -r '.nodes.nixpkgs.locked.rev // empty' "$lock" 2>/dev/null) && [ -n "$rev" ]; then
  override+=(--override-input nixpkgs "github:nixos/nixpkgs/$rev")
fi

# Empreinte de ce qui demande une reconstruction (tout sauf le QML).
sources() {
  find src CMakeLists.txt package.nix flake.nix flake.lock -type f -print0 |
    sort -z | xargs -0 sha256sum | sha256sum | cut -d' ' -f1
}

# Dernière construction (empreinte, nixpkgs, chemin) : reprise au lancement
# sans repasser par nix build (plusieurs secondes d'évaluation du flake).
cache="$state/dev-build"
pkg="" built="" pid=""
build() {
  echo "== $(date +%T) construction"
  local h
  h=$(sources)
  pkg=$(nix build --no-link --print-out-paths "${override[@]}" .#default) || return 1
  built=$h
  printf '%s %s %s\n' "$built" "$rev" "$pkg" >"$cache"
}
reuse() {
  local h r p
  read -r h r p 2>/dev/null <"$cache" || return 1
  [ "$r" = "$rev" ] && [ -e "$p" ] || return 1
  pkg=$p built=$h
  echo "== $(date +%T) construction précédente reprise"
}
start() {
  INTERVAL_TIMER_QML_DIR="$PWD/qml" QT_FORCE_STDERR_LOGGING=1 \
    "$pkg/bin/interval-timer" &
  pid=$!
  echo "== $(date +%T) app lancée ($pid)"
}

reuse || build
start
# Si les sources ont changé depuis la construction reprise, le premier tour
# de boucle reconstruit.
while kill -0 "$pid" 2>/dev/null; do
  sleep 2
  now=$(sources)
  [ "$now" != "$built" ] || continue
  if build; then
    kill "$pid" 2>/dev/null || true
    wait "$pid" 2>/dev/null || true
    start
  else
    built=$now   # ne pas reconstruire en boucle tant que rien ne bouge
    echo "== construction en échec : l'app actuelle continue"
  fi
done
echo "== $(date +%T) app fermée"
