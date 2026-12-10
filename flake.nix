{
  description = "Minuteur fractionné (travail / récupération) en QML";

  inputs.nixpkgs.url = "github:nixos/nixpkgs/nixpkgs-unstable";

  outputs =
    { self, nixpkgs }:
    let
      systems = [
        "x86_64-linux"
        "aarch64-linux"
      ];
      forAll = f: nixpkgs.lib.genAttrs systems (system: f nixpkgs.legacyPackages.${system});
    in
    {
      packages = forAll (
        pkgs:
        let
          default = pkgs.callPackage ./package.nix { };
        in
        {
          inherit default;

          # Version de développement : charge qml/ depuis le dossier courant
          # (le dépôt local) et recharge la fenêtre à chaque modification.
          # Les changements du lanceur C++ ou des sons demandent de relancer.
          dev = pkgs.writeShellScriptBin "interval-timer-dev" ''
            dir="''${INTERVAL_TIMER_QML_DIR:-$PWD/qml}"
            if [ ! -f "$dir/main.qml" ]; then
              echo "interval-timer-dev : $dir/main.qml introuvable (lancer depuis le dépôt)" >&2
              exit 1
            fi
            INTERVAL_TIMER_QML_DIR="$dir" exec ${pkgs.lib.getExe default} "$@"
          '';
        }
      );

      apps = forAll (
        pkgs:
        let
          p = self.packages.${pkgs.stdenv.hostPlatform.system};
        in
        {
          default = {
            type = "app";
            program = pkgs.lib.getExe p.default;
          };
          dev = {
            type = "app";
            program = "${p.dev}/bin/interval-timer-dev";
          };
        }
      );

      formatter = forAll (pkgs: pkgs.nixfmt);
    };
}
