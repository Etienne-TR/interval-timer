import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import QtQuick.Shapes
import QtMultimedia
import QtCore

ApplicationWindow {
    id: win
    width: 380
    height: 560
    minimumWidth: 320
    minimumHeight: 480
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
        readonly property color work: "#4ade80"
        readonly property color rest: "#60a5fa"
    }

    // ---- Réglages (gardés d'un lancement à l'autre) ----------------------
    Settings {
        id: settings
        location: StandardPaths.writableLocation(StandardPaths.GenericConfigLocation) + "/interval-timer.ini"
        property int workSeconds: 30
        property int restSeconds: 15
    }

    // ---- État ------------------------------------------------------------
    // phase : "idle" (prêt), "work" ou "rest"
    property string phase: "idle"
    property bool running: false
    property int cycle: 0
    property real phaseMs: settings.workSeconds * 1000   // durée de la phase en cours
    property real remainingMs: phaseMs                    // temps restant
    property real endTime: 0                              // horodatage de fin (si running)

    readonly property color phaseColor: phase === "rest" ? theme.rest : theme.work
    readonly property real fraction: phaseMs > 0 ? Math.max(0, Math.min(1, remainingMs / phaseMs)) : 0

    function durationOf(p) {
        return (p === "rest" ? settings.restSeconds : settings.workSeconds) * 1000
    }

    function enterPhase(p, startAt) {
        phase = p
        if (p === "work")
            cycle += 1
        phaseMs = durationOf(p)
        endTime = startAt + phaseMs
        remainingMs = phaseMs
        ;(p === "work" ? workSound : restSound).play()
    }

    function toggle() {
        if (running) {
            remainingMs = Math.max(0, endTime - Date.now())
            running = false
        } else {
            if (phase === "idle")
                enterPhase("work", Date.now())
            else
                endTime = Date.now() + remainingMs
            running = true
        }
    }

    function reset() {
        running = false
        phase = "idle"
        cycle = 0
        phaseMs = durationOf("work")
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
            while (now >= win.endTime) {
                const next = win.phase === "work" ? "rest" : "work"
                win.enterPhase(next, win.endTime)
            }
            win.remainingMs = win.endTime - now
        }
    }

    // Réglages modifiés hors course : la phase affichée suit.
    Connections {
        target: settings
        function onWorkSecondsChanged() { if (win.phase === "idle") win.reset() }
    }

    SoundEffect { id: workSound; source: Qt.resolvedUrl("work.wav") }
    SoundEffect { id: restSound; source: Qt.resolvedUrl("rest.wav") }

    function fmt(ms) {
        const s = Math.ceil(ms / 1000)
        const m = Math.floor(s / 60)
        const r = s % 60
        return m + ":" + (r < 10 ? "0" : "") + r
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
                    text: win.phase === "work" ? "Travail"
                        : win.phase === "rest" ? "Récupération" : "Prêt"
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
                    opacity: !win.running && win.phase !== "idle" ? 0.5 : 1
                    Behavior on opacity { NumberAnimation { duration: 150 } }
                }
                Label {
                    Layout.alignment: Qt.AlignHCenter
                    text: win.cycle > 0 ? "Cycle " + win.cycle : " "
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
                ToolTip.text: win.running ? "Pause (Espace)" : "Démarrer (Espace)"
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

                DurationRow {
                    label: "Travail"
                    accent: theme.work
                    value: settings.workSeconds
                    onEdited: (v) => settings.workSeconds = v
                }
                DurationRow {
                    label: "Récupération"
                    accent: theme.rest
                    value: settings.restSeconds
                    onEdited: (v) => settings.restSeconds = v
                }
            }
        }
    }

    // Ligne « libellé ……… [− 0:30 +] »
    component DurationRow: RowLayout {
        id: row
        property string label
        property color accent
        property int value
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
            from: 5
            to: 60 * 60
            stepSize: 5
            editable: true
            value: row.value
            onValueModified: row.edited(value)
            implicitWidth: 150

            textFromValue: (v) => win.fmt(v * 1000)
            valueFromText: (t) => {
                const parts = t.split(":").map(x => parseInt(x, 10) || 0)
                return parts.length > 1 ? parts[0] * 60 + parts[1] : parts[0]
            }
            validator: RegularExpressionValidator { regularExpression: /^\d{1,2}(:\d{0,2})?$/ }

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
