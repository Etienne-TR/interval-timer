import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import QtQuick.Shapes
import QtMultimedia
import QtCore

ApplicationWindow {
    id: win
    width: 380
    height: 640
    minimumWidth: 320
    minimumHeight: 560
    visible: true
    title: "Minuteur fractionné"
    color: theme.bg

    QtObject {
        id: theme
        readonly property color bg: "#1e2127"
        readonly property color surface: "#282c34"
        readonly property color track: "#3a3f4b"
        readonly property color text: "#e8eaed"
        readonly property color muted: "#9aa0a6"
        readonly property color prep: "#fbbf24"
        readonly property color work: "#4ade80"
        readonly property color rest: "#60a5fa"
    }

    // ---- Réglages (gardés d'un lancement à l'autre) ----------------------
    Settings {
        id: settings
        location: StandardPaths.writableLocation(StandardPaths.GenericConfigLocation) + "/interval-timer.ini"
        property int prepSeconds: 20   // délai avant la première répétition (0 = aucun)
        property int workSeconds: 50
        property int restSeconds: 90
        property int rounds: 4         // nombre de répétitions (0 = sans fin)
    }

    // ---- État ------------------------------------------------------------
    // phase : "idle" (prêt), "prep" (délai de départ, joué une seule fois),
    // "work", "rest" ou "done" (toutes les répétitions faites).
    // Enchaînement : prep → work → rest → work → … → work → done
    // (pas de récupération après la dernière répétition).
    property string phase: "idle"
    property bool running: false
    property int cycle: 0
    property real phaseMs: firstDuration()   // durée de la phase en cours
    property real remainingMs: phaseMs       // temps restant
    property real endTime: 0                 // horodatage de fin (si running)

    function colorOf(p) {
        return p === "prep" ? theme.prep : p === "rest" ? theme.rest : theme.work
    }
    readonly property string displayPhase: phase === "idle" ? firstPhase() : phase
    readonly property color phaseColor: colorOf(displayPhase)
    readonly property real fraction: phase === "done" ? 1
        : phaseMs > 0 ? Math.max(0, Math.min(1, remainingMs / phaseMs)) : 0

    function firstPhase() { return settings.prepSeconds > 0 ? "prep" : "work" }
    function firstDuration() { return durationOf(firstPhase()) }

    function durationOf(p) {
        return (p === "prep" ? settings.prepSeconds
              : p === "rest" ? settings.restSeconds : settings.workSeconds) * 1000
    }

    function enterPhase(p, startAt) {
        phase = p
        if (p === "done") {
            running = false
            phaseMs = 0
            remainingMs = 0
            doneSound.play()
            return
        }
        if (p === "work")
            cycle += 1
        phaseMs = durationOf(p)
        endTime = startAt + phaseMs
        remainingMs = phaseMs
        // Pas de bip au début du délai : il démarre avec le clic.
        if (p === "work") workSound.play()
        else if (p === "rest") restSound.play()
    }

    function nextPhase() {
        if (phase === "prep" || phase === "rest")
            return "work"
        // fin d'une phase de travail
        return settings.rounds > 0 && cycle >= settings.rounds ? "done" : "rest"
    }

    function toggle() {
        if (running) {
            remainingMs = Math.max(0, endTime - Date.now())
            running = false
        } else {
            if (phase === "done")
                reset()
            if (phase === "idle")
                enterPhase(firstPhase(), Date.now())
            else
                endTime = Date.now() + remainingMs
            running = true
        }
    }

    function reset() {
        running = false
        phase = "idle"
        cycle = 0
        phaseMs = firstDuration()
        remainingMs = phaseMs
    }

    // Le temps est calculé à partir de l'heure de fin et non en comptant les
    // ticks : pas de dérive, même si la fenêtre est cachée ou ralentie.
    Timer {
        interval: 33
        repeat: true
        running: win.running
        onTriggered: {
            const now = Date.now()
            // Boucle au cas où plusieurs phases se seraient écoulées d'un coup.
            while (win.running && now >= win.endTime)
                win.enterPhase(win.nextPhase(), win.endTime)
            if (win.running)
                win.remainingMs = win.endTime - now
        }
    }

    // Réglages modifiés à l'arrêt : l'affichage de départ suit.
    Connections {
        target: settings
        function onPrepSecondsChanged() { if (win.phase === "idle") win.reset() }
        function onWorkSecondsChanged() { if (win.phase === "idle") win.reset() }
    }

    SoundEffect { id: workSound; source: soundDir + "/work.wav" }
    SoundEffect { id: restSound; source: soundDir + "/rest.wav" }
    SoundEffect { id: doneSound; source: soundDir + "/done.wav" }

    function fmt(ms) {
        const s = Math.ceil(ms / 1000)
        const m = Math.floor(s / 60)
        const r = s % 60
        return m + ":" + (r < 10 ? "0" : "") + r
    }

    function cycleText() {
        const total = settings.rounds > 0 ? settings.rounds : "∞"
        if (phase === "idle" || phase === "prep")
            return settings.rounds > 0 ? settings.rounds + " répétitions" : "Répétitions sans fin"
        return "Cycle " + cycle + " / " + total
    }

    // Raccourcis : Espace = lecture / pause, R = remise à zéro.
    Shortcut { sequence: "Space"; onActivated: win.toggle() }
    Shortcut { sequence: "R"; onActivated: win.reset() }
    Shortcut { sequence: StandardKey.Quit; onActivated: Qt.quit() }

    // ---- Interface -------------------------------------------------------
    ColumnLayout {
        anchors.fill: parent
        anchors.margins: 24
        spacing: 20

        // Anneau de progression
        Item {
            id: dial
            Layout.fillWidth: true
            Layout.fillHeight: true
            Layout.minimumHeight: 200

            readonly property real size: Math.min(width, height)
            readonly property real stroke: Math.max(10, size * 0.07)
            readonly property real radius: (size - stroke) / 2

            Shape {
                anchors.centerIn: parent
                width: dial.size
                height: dial.size
                preferredRendererType: Shape.CurveRenderer

                ShapePath {
                    strokeColor: theme.track
                    strokeWidth: dial.stroke
                    fillColor: "transparent"
                    capStyle: ShapePath.RoundCap
                    PathAngleArc {
                        centerX: dial.size / 2; centerY: dial.size / 2
                        radiusX: dial.radius; radiusY: dial.radius
                        startAngle: 0; sweepAngle: 360
                    }
                }
                ShapePath {
                    strokeColor: win.phaseColor
                    strokeWidth: dial.stroke
                    fillColor: "transparent"
                    capStyle: ShapePath.RoundCap
                    PathAngleArc {
                        centerX: dial.size / 2; centerY: dial.size / 2
                        radiusX: dial.radius; radiusY: dial.radius
                        startAngle: -90
                        sweepAngle: 360 * win.fraction
                    }
                }
            }

            ColumnLayout {
                anchors.centerIn: parent
                spacing: 4

                Label {
                    Layout.alignment: Qt.AlignHCenter
                    text: ({ idle: "Prêt", prep: "Préparation", work: "Travail",
                             rest: "Récupération", done: "Terminé" })[win.phase]
                    color: win.phase === "idle" ? theme.muted : win.phaseColor
                    font.pixelSize: Math.max(14, dial.size * 0.07)
                    font.weight: Font.DemiBold
                    font.capitalization: Font.AllUppercase
                    font.letterSpacing: 2
                }
                Label {
                    Layout.alignment: Qt.AlignHCenter
                    text: win.fmt(win.remainingMs)
                    color: theme.text
                    font.pixelSize: Math.max(32, dial.size * 0.22)
                    font.weight: Font.Light
                    font.features: { "tnum": 1 }
                    opacity: !win.running && win.phase !== "idle" && win.phase !== "done" ? 0.5 : 1
                    Behavior on opacity { NumberAnimation { duration: 150 } }
                }
                Label {
                    Layout.alignment: Qt.AlignHCenter
                    text: win.cycleText()
                    color: theme.muted
                    font.pixelSize: Math.max(12, dial.size * 0.05)
                }
            }
        }

        // Boutons
        RowLayout {
            Layout.alignment: Qt.AlignHCenter
            spacing: 16

            RoundButton {
                id: resetBtn
                implicitWidth: 56; implicitHeight: 56
                enabled: win.phase !== "idle"
                onClicked: win.reset()
                ToolTip.visible: hovered
                ToolTip.text: "Remettre à zéro (R)"
                background: Rectangle {
                    radius: width / 2
                    color: resetBtn.down ? Qt.lighter(theme.surface, 1.4)
                         : resetBtn.hovered ? Qt.lighter(theme.surface, 1.2) : theme.surface
                }
                contentItem: Shape {
                    opacity: resetBtn.enabled ? 1 : 0.35
                    preferredRendererType: Shape.CurveRenderer
                    // Flèche circulaire
                    ShapePath {
                        strokeColor: theme.text; strokeWidth: 2.5
                        fillColor: "transparent"; capStyle: ShapePath.RoundCap
                        PathAngleArc {
                            centerX: 28; centerY: 28; radiusX: 10; radiusY: 10
                            startAngle: -60; sweepAngle: 300
                        }
                    }
                    ShapePath {
                        strokeColor: "transparent"; fillColor: theme.text
                        startX: 33; startY: 14
                        PathLine { x: 39; y: 20 }
                        PathLine { x: 31; y: 22 }
                        PathLine { x: 33; y: 14 }
                    }
                }
            }

            RoundButton {
                id: playBtn
                implicitWidth: 80; implicitHeight: 80
                onClicked: win.toggle()
                ToolTip.visible: hovered
                ToolTip.text: win.running ? "Pause (Espace)"
                            : win.phase === "done" ? "Recommencer (Espace)" : "Démarrer (Espace)"
                background: Rectangle {
                    radius: width / 2
                    color: playBtn.down ? Qt.darker(win.phaseColor, 1.25)
                         : playBtn.hovered ? Qt.lighter(win.phaseColor, 1.1) : win.phaseColor
                    Behavior on color { ColorAnimation { duration: 200 } }
                }
                contentItem: Item {
                    // Triangle (lecture)
                    Shape {
                        anchors.fill: parent
                        visible: !win.running
                        preferredRendererType: Shape.CurveRenderer
                        ShapePath {
                            strokeColor: "transparent"; fillColor: theme.bg
                            startX: 33; startY: 26
                            PathLine { x: 56; y: 40 }
                            PathLine { x: 33; y: 54 }
                            PathLine { x: 33; y: 26 }
                        }
                    }
                    // Deux barres (pause)
                    Row {
                        anchors.centerIn: parent
                        visible: win.running
                        spacing: 8
                        Rectangle { width: 7; height: 26; radius: 2; color: theme.bg }
                        Rectangle { width: 7; height: 26; radius: 2; color: theme.bg }
                    }
                }
            }

            // Pendant symétrique du bouton de remise à zéro, pour centrer Lecture.
            Item { implicitWidth: 56; implicitHeight: 56 }
        }

        // Réglages
        Rectangle {
            Layout.fillWidth: true
            implicitHeight: settingsCol.implicitHeight + 24
            radius: 12
            color: theme.surface

            ColumnLayout {
                id: settingsCol
                anchors.fill: parent
                anchors.margins: 12
                spacing: 8

                SettingRow {
                    label: "Préparation"
                    accent: theme.prep
                    from: 0
                    value: settings.prepSeconds
                    onEdited: (v) => settings.prepSeconds = v
                }
                SettingRow {
                    label: "Travail"
                    accent: theme.work
                    value: settings.workSeconds
                    onEdited: (v) => settings.workSeconds = v
                }
                SettingRow {
                    label: "Récupération"
                    accent: theme.rest
                    value: settings.restSeconds
                    onEdited: (v) => settings.restSeconds = v
                }
                SettingRow {
                    label: "Répétitions"
                    accent: theme.muted
                    duration: false
                    value: settings.rounds
                    onEdited: (v) => settings.rounds = v
                }
            }
        }
    }

    // Ligne « libellé ……… [− 0:30 +] » : une durée en secondes (affichée
    // m:ss, pas de 5 s) ou un nombre de répétitions (0 = ∞).
    component SettingRow: RowLayout {
        id: row
        property string label
        property color accent
        property int value
        property bool duration: true
        property int from: duration ? 5 : 0
        signal edited(int v)
        spacing: 10

        Rectangle { width: 10; height: 10; radius: 5; color: row.accent }
        Label {
            text: row.label
            color: theme.text
            font.pixelSize: 15
            Layout.fillWidth: true
        }
        SpinBox {
            id: spin
            from: row.from
            to: row.duration ? 60 * 60 : 99
            stepSize: row.duration ? 5 : 1
            editable: true
            value: row.value
            onValueModified: row.edited(value)
            implicitWidth: 150

            textFromValue: (v) => row.duration ? win.fmt(v * 1000) : (v === 0 ? "∞" : String(v))
            valueFromText: (t) => {
                if (!row.duration)
                    return t === "∞" ? 0 : (parseInt(t, 10) || 0)
                const parts = t.split(":").map(x => parseInt(x, 10) || 0)
                return parts.length > 1 ? parts[0] * 60 + parts[1] : parts[0]
            }
            validator: RegularExpressionValidator {
                regularExpression: row.duration ? /^\d{1,2}(:\d{0,2})?$/ : /^(\d{1,2}|∞)$/
            }

            palette.base: theme.bg
            palette.text: theme.text
            palette.button: theme.track
            palette.buttonText: theme.text
            palette.mid: theme.track
            palette.highlight: row.accent
            font.pixelSize: 15
            font.features: { "tnum": 1 }
        }
    }
}
