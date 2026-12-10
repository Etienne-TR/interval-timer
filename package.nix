{
  lib,
  stdenv,
  cmake,
  qt6,
  sox,
  makeDesktopItem,
  copyDesktopItems,
}:

stdenv.mkDerivation {
  pname = "interval-timer";
  version = "0.1.0";

  src = lib.fileset.toSource {
    root = ./.;
    fileset = lib.fileset.unions [
      ./CMakeLists.txt
      ./src
      ./qml
      ./icon.svg
    ];
  };

  nativeBuildInputs = [
    cmake
    qt6.wrapQtAppsHook
    sox
    copyDesktopItems
  ];

  # Modules QML importés par main.qml : le hook en déduit QML_IMPORT_PATH et
  # QT_PLUGIN_PATH pour l'enveloppe du binaire.
  buildInputs = [
    qt6.qtbase
    qt6.qtdeclarative
    qt6.qtmultimedia
    qt6.qtwayland
    qt6.qtsvg
  ];

  # Les signaux sonores sont synthétisés ici (dans le dossier de
  # construction, où CMake les installe) : pas de binaire dans le dépôt.
  #  - travail : deux bips aigus et brefs ;
  #  - transition : un bip bref, de hauteur moyenne ;
  #  - récupération : un bip plus grave et plus long ;
  #  - fin de séance : trois notes montantes.
  postConfigure = ''
    beep() { sox -q -n -r 48000 -b 16 -c 1 "$1" synth "$2" sine "$3" fade q 0.005 "$2" 0.04 vol 0.6; }
    beep b1.wav 0.12 1046
    sox -q -n -r 48000 -b 16 -c 1 gap.wav trim 0 0.08
    sox -q b1.wav gap.wav b1.wav work.wav
    beep trans.wav 0.10 784
    beep rest.wav 0.45 659
    beep n1.wav 0.14 784
    beep n2.wav 0.14 988
    beep n3.wav 0.40 1175
    sox -q n1.wav gap.wav n2.wav gap.wav n3.wav done.wav
  '';

  desktopItems = [
    (makeDesktopItem {
      name = "interval-timer";
      desktopName = "Minuteur fractionné";
      comment = "Alterner temps de travail et temps de récupération";
      exec = "interval-timer";
      icon = "interval-timer";
      categories = [ "Utility" ];
      startupWMClass = "interval-timer";
    })
  ];

  meta = {
    description = "Minuteur fractionné (travail / récupération) en QML";
    license = lib.licenses.mit;
    platforms = lib.platforms.linux;
    mainProgram = "interval-timer";
  };
}
