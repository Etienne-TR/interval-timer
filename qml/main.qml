import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import QtQuick.Shapes
import QtMultimedia
import QtCore

ApplicationWindow {
    id: win
    width: 500
    height: 760
    minimumWidth: 400
    minimumHeight: 600
    visible: true
    title: "Minuteur fractionné"
    color: theme.bg

    QtObject {
        id: theme
        readonly property color bg: "#1e2127"
        readonly property color surface: "#282c34"
        readonly property color hover: "#2b3038"
        readonly property color line: "#30353e"
        readonly property color track: "#3a3f4b"
        readonly property color text: "#e8eaed"
        readonly property color muted: "#9aa0a6"
        readonly property color danger: "#f87171"
        readonly property color prep: "#fbbf24"
        readonly property color work: "#4ade80"
        readonly property color trans: "#c084fc"
        readonly property color rest: "#60a5fa"
    }

    // Couleurs des contrôles (style Basic) : champs et compteurs.
    palette {
        window: theme.surface
        windowText: theme.text
        base: theme.bg
        alternateBase: theme.surface
        text: theme.text
        button: theme.track
        buttonText: theme.text
        highlight: theme.work
        highlightedText: theme.bg
        placeholderText: theme.muted
        light: theme.surface
        midlight: theme.surface
        mid: theme.track
        dark: theme.muted
    }

    // ---- Types d'étape -----------------------------------------------------
    // La couleur et le son dépendent du type. Préparation : jouée seulement à
    // la première répétition, sans bip (elle démarre avec le clic).
    readonly property var types: [
        { key: "prep", name: "Préparation" },
        { key: "work", name: "Travail" },
        { key: "trans", name: "Transition" },
        { key: "rest", name: "Récupération" }
    ]
    readonly property var typeKeys: types.map(t => t.key)
    function typeName(k) { return (types.find(t => t.key === k) || types[1]).name }
    function colorOf(k) {
        return ({ prep: theme.prep, work: theme.work, trans: theme.trans, rest: theme.rest })[k] ?? theme.work
    }
    function labelOf(s) { return s.label !== "" ? s.label : typeName(s.type) }

    // ---- Réglages (gardés d'un lancement à l'autre) ----------------------
    Settings {
        id: settings
        location: StandardPaths.writableLocation(StandardPaths.GenericConfigLocation) + "/interval-timer.ini"
        property string steps: ""      // étapes d'une répétition, en JSON
        property int rounds: 4         // nombre de répétitions (0 = sans fin)
        property bool voice: true      // annonces vocales
    }

    // Étapes d'une répétition, dans l'ordre : { label, type, seconds }.
    ListModel { id: stepModel }

    // Étapes par défaut, reprises des anciens réglages fixes s'ils existent.
    function defaultSteps() {
        const old = (k, d) => { const v = settings.value(k, d); return v === undefined ? d : Number(v) }
        const prep = old("prepSeconds", 20), work = old("workSeconds", 50)
        const work2 = old("work2Seconds", 0), trans = old("transSeconds", 0)
        const rest = old("restSeconds", 90)
        const out = []
        if (prep > 0) out.push({ label: "Préparation", type: "prep", seconds: prep })
        out.push({ label: work2 > 0 ? "Travail 1" : "Travail", type: "work", seconds: work })
        if (trans > 0) out.push({ label: "Transition", type: "trans", seconds: trans })
        if (work2 > 0) {
            out.push({ label: "Travail 2", type: "work", seconds: work2 })
            if (trans > 0) out.push({ label: "Transition", type: "trans", seconds: trans })
        }
        out.push({ label: "Récupération", type: "rest", seconds: rest })
        return out
    }

    function loadSteps() {
        let list = null
        try { list = JSON.parse(settings.steps) } catch (e) { }
        if (!Array.isArray(list) || list.length === 0)
            list = defaultSteps()
        stepModel.clear()
        for (const s of list)
            stepModel.append({
                label: String(s.label ?? ""),
                type: typeKeys.includes(s.type) ? s.type : "work",
                seconds: Math.max(0, Number(s.seconds) || 0)
            })
        saveSteps()
    }

    function saveSteps() {
        const list = []
        for (let i = 0; i < stepModel.count; i++) {
            const s = stepModel.get(i)
            list.push({ label: s.label, type: s.type, seconds: s.seconds })
        }
        settings.steps = JSON.stringify(list)
    }

    // À appeler après chaque modification des étapes ou des répétitions.
    function stepsEdited() {
        saveSteps()
        if (phase === "idle")
            preview()
        voicePrepare.restart()
    }

    Component.onCompleted: { loadSteps(); reset(); voicePrepare.restart() }

    // ---- Déroulement -------------------------------------------------------
    // phase : "idle" (prêt), "run" (séance en cours, en marche ou en pause)
    // ou "done" (toutes les répétitions faites).
    property string phase: "idle"
    property bool running: false
    property int round: 0
    property var seq: []            // indices des étapes jouées dans cette répétition
    property int seqPos: 0          // position dans seq
    property string curType: "work"
    property string curLabel: ""
    property real phaseMs: 0        // durée de l'étape en cours
    property real remainingMs: 0    // temps restant
    property real endTime: 0        // horodatage de fin (si running)

    readonly property bool sessionActive: phase === "run"
    readonly property color phaseColor: colorOf(curType)
    readonly property real fraction: phase === "done" ? 1
        : phaseMs > 0 ? Math.max(0, Math.min(1, remainingMs / phaseMs)) : 0
    // Répétitions terminées : celles d'avant la répétition en cours, ou
    // toutes une fois la séance finie.
    readonly property int roundsDone: phase === "done" ? round : Math.max(0, round - 1)

    function isLastRound(r) { return settings.rounds > 0 && r >= settings.rounds }

    // Étapes jouées à la répétition r : les étapes à 0 sont sautées, la
    // préparation n'est jouée qu'à la première, et la dernière répétition
    // s'arrête sur son dernier temps de travail (ni transition ni
    // récupération avant la fin de séance).
    function sequenceFor(r) {
        const idx = []
        for (let i = 0; i < stepModel.count; i++) {
            const s = stepModel.get(i)
            if (s.seconds <= 0 || (s.type === "prep" && r > 1))
                continue
            idx.push(i)
        }
        if (isLastRound(r))
            while (idx.length && ["trans", "rest"].includes(stepModel.get(idx[idx.length - 1]).type))
                idx.pop()
        return idx
    }

    function showStep(i) {
        const s = stepModel.get(i)
        curType = s.type
        curLabel = labelOf(s)
        phaseMs = s.seconds * 1000
    }

    // État affiché avant le départ : la première étape jouée.
    function preview() {
        const first = sequenceFor(1)
        if (first.length) {
            showStep(first[0])
        } else {
            curType = "work"
            curLabel = ""
            phaseMs = 0
        }
        remainingMs = phaseMs
    }

    function enterStep(pos, startAt) {
        seqPos = pos
        const s = stepModel.get(seq[pos])
        showStep(seq[pos])
        endTime = startAt + phaseMs
        remainingMs = phaseMs
        if (curType === "work") workSound.play()
        else if (curType === "trans") transSound.play()
        else if (curType === "rest") restSound.play()

        // Annonce : la répétition au début de sa première étape hors
        // préparation, puis l'étape elle-même.
        const texts = []
        const firstMain = seq.findIndex(i => stepModel.get(i).type !== "prep")
        if (pos === firstMain && settings.rounds !== 1)
            texts.push(roundText(round))
        texts.push(stepText(s))
        announce(texts)
    }

    function finish() {
        phase = "done"
        running = false
        remainingMs = 0
        doneSound.play()
        announce(["Séance terminée."])
    }

    function advance(startAt) {
        if (seqPos + 1 < seq.length) {
            enterStep(seqPos + 1, startAt)
            return
        }
        if (isLastRound(round)) {
            finish()
            return
        }
        round += 1
        seq = sequenceFor(round)
        if (seq.length === 0)
            finish()
        else
            enterStep(0, startAt)
    }

    function toggle() {
        if (running) {
            remainingMs = Math.max(0, endTime - Date.now())
            running = false
            return
        }
        if (phase === "done")
            reset()
        if (phase === "idle") {
            round = 1
            seq = sequenceFor(1)
            if (seq.length === 0)
                return              // rien à jouer
            phase = "run"
            enterStep(0, Date.now())
        } else {
            endTime = Date.now() + remainingMs
        }
        running = true
    }

    function reset() {
        running = false
        phase = "idle"
        round = 0
        seq = []
        seqPos = 0
        stopVoice()
        preview()
    }

    // Le temps est calculé à partir de l'heure de fin et non en comptant les
    // ticks : pas de dérive, même si la fenêtre est cachée ou ralentie.
    Timer {
        interval: 33
        repeat: true
        running: win.running
        onTriggered: {
            const now = Date.now()
            // Boucle au cas où plusieurs étapes se seraient écoulées d'un coup.
            while (win.running && now >= win.endTime)
                win.advance(win.endTime)
            if (win.running)
                win.remainingMs = win.endTime - now
        }
    }

    SoundEffect { id: workSound; source: soundDir + "/work.wav" }
    SoundEffect { id: transSound; source: soundDir + "/trans.wav" }
    SoundEffect { id: restSound; source: soundDir + "/rest.wav" }
    SoundEffect { id: doneSound; source: soundDir + "/done.wav" }

    // ---- Annonces vocales (Piper, voir src/voice.cpp) ----------------------
    readonly property bool voiceAvailable: typeof voice !== "undefined" && voice.available

    function durationWords(sec) {
        const m = Math.floor(sec / 60), s = sec % 60
        if (m === 0) return s + (s > 1 ? " secondes" : " seconde")
        return m + (m > 1 ? " minutes" : " minute") + (s ? " " + s : "")
    }
    function stepText(s) { return labelOf(s) + ", " + durationWords(s.seconds) + "." }
    function roundText(r) {
        if (isLastRound(r)) return "Dernière répétition."
        return settings.rounds > 0 ? "Répétition " + r + " sur " + settings.rounds + "." : "Répétition " + r + "."
    }

    // Toutes les phrases d'une séance, synthétisées à l'avance pour que
    // l'annonce parte sans attendre au changement d'étape.
    Timer {
        id: voicePrepare
        interval: 800
        onTriggered: {
            if (!win.voiceAvailable || !settings.voice)
                return
            const texts = []
            for (let i = 0; i < stepModel.count; i++)
                if (stepModel.get(i).seconds > 0)
                    texts.push(win.stepText(stepModel.get(i)))
            const n = settings.rounds > 0 ? settings.rounds : 20
            if (settings.rounds !== 1)
                for (let r = 1; r <= Math.min(n, 30); r++)
                    texts.push(win.roundText(r))
            texts.push("Séance terminée.")
            voice.prepare(texts)
        }
    }

    property var voiceQueue: []
    property string voiceWaiting: ""

    function announce(texts) {
        if (!voiceAvailable || !settings.voice)
            return
        stopVoice()
        voiceQueue = texts
        voiceDelay.restart()        // laisser passer le bip
    }
    function stopVoice() {
        voiceDelay.stop()
        voiceQueue = []
        voiceWaiting = ""
        voicePlayer.stop()
    }
    function playNextVoice() {
        if (voiceQueue.length === 0)
            return
        const t = voiceQueue[0]
        voiceQueue = voiceQueue.slice(1)
        const url = voice.cached(t)
        if (url.toString() !== "") {
            voicePlayer.source = url
            voicePlayer.play()
        } else {
            voiceWaiting = t        // pas encore prête : jouée dès qu'elle l'est
            voice.request(t)
        }
    }

    Timer { id: voiceDelay; interval: 450; onTriggered: win.playNextVoice() }

    MediaPlayer {
        id: voicePlayer
        audioOutput: AudioOutput { }
        onMediaStatusChanged: if (mediaStatus === MediaPlayer.EndOfMedia) win.playNextVoice()
    }

    Connections {
        target: win.voiceAvailable ? voice : null
        function onReady(text, url) {
            if (text !== win.voiceWaiting)
                return
            win.voiceWaiting = ""
            voicePlayer.source = url
            voicePlayer.play()
        }
    }

    // ---- Textes ------------------------------------------------------------
    function fmt(ms) {
        const s = Math.ceil(ms / 1000)
        const m = Math.floor(s / 60)
        const r = s % 60
        return m + ":" + (r < 10 ? "0" : "") + r
    }

    function centerLabel() {
        if (phase === "idle") return phaseMs > 0 ? "Prêt" : "Aucune étape"
        if (phase === "done") return "Terminé"
        return curLabel
    }

    function cycleText() {
        if (phase === "idle")
            return settings.rounds > 0 ? settings.rounds + " répétitions" : "Répétitions sans fin"
        const n = roundsDone
        if (settings.rounds > 0)
            return n + " / " + settings.rounds + (settings.rounds > 1 ? " faites" : " faite")
        return n + (n > 1 ? " faites" : " faite")
    }

    // Raccourcis : Espace = lecture / pause, R = remise à zéro (sans effet
    // pendant la saisie dans un champ, qui garde ces touches).
    Shortcut { sequence: "Space"; enabled: !editor.opened; onActivated: win.toggle() }
    Shortcut { sequence: "R"; enabled: !editor.opened; onActivated: win.reset() }
    Shortcut { sequence: StandardKey.Quit; onActivated: Qt.quit() }

    // Un clic hors des champs leur retire le focus (Espace redevient Lecture).
    TapHandler { onTapped: win.contentItem.forceActiveFocus() }

    // ---- Interface -------------------------------------------------------
    ColumnLayout {
        anchors.fill: parent
        anchors.margins: 20
        spacing: 16

        // Anneau de progression
        Item {
            id: dial
            Layout.fillWidth: true
            Layout.fillHeight: true
            Layout.minimumHeight: 180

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
                width: dial.size * 0.75
                spacing: 4

                Label {
                    Layout.alignment: Qt.AlignHCenter
                    Layout.maximumWidth: parent.width
                    elide: Text.ElideRight
                    text: win.centerLabel()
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
                    opacity: !win.running && win.phase === "run" ? 0.5 : 1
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
                focusPolicy: Qt.NoFocus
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
                focusPolicy: Qt.NoFocus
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

        // ---- Étapes : lignes simples, un clic ouvre l'édition -------------
        ColumnLayout {
            Layout.fillWidth: true
            spacing: 0

            SectionTitle { text: "Étapes d'une répétition" }

            ListView {
                id: stepList
                Layout.fillWidth: true
                Layout.preferredHeight: contentHeight
                Layout.maximumHeight: 6 * 44        // au-delà, la liste défile
                clip: true
                model: stepModel
                interactive: contentHeight > height
                boundsBehavior: Flickable.StopAtBounds
                ScrollBar.vertical: ScrollBar { policy: stepList.interactive ? ScrollBar.AsNeeded : ScrollBar.AlwaysOff }

                moveDisplaced: Transition { NumberAnimation { property: "y"; duration: 140; easing.type: Easing.OutQuad } }
                displaced: Transition { NumberAnimation { property: "y"; duration: 140; easing.type: Easing.OutQuad } }

                delegate: StepRow { }
            }

            FlatButton {
                Layout.topMargin: 4
                text: "+  Ajouter une étape"
                enabled: !win.sessionActive
                onClicked: editor.openNew()
            }
        }

        // ---- Séance ------------------------------------------------------
        ColumnLayout {
            Layout.fillWidth: true
            spacing: 0

            SectionTitle { text: "Séance" }

            RowLayout {
                Layout.fillWidth: true
                Layout.preferredHeight: 44
                spacing: 10
                Label {
                    text: "Répétitions"
                    color: theme.text
                    font.pixelSize: 15
                    Layout.fillWidth: true
                }
                SpinBox {
                    from: 0
                    to: 99
                    editable: true
                    value: settings.rounds
                    implicitWidth: 130
                    font.pixelSize: 15
                    onValueModified: { settings.rounds = value; win.stepsEdited() }
                    textFromValue: (v) => v === 0 ? "∞" : String(v)
                    valueFromText: (t) => t === "∞" ? 0 : (parseInt(t, 10) || 0)
                    validator: RegularExpressionValidator { regularExpression: /^(\d{1,2}|∞)$/ }
                    ToolTip.visible: hovered
                    ToolTip.text: "0 = sans fin"
                    ToolTip.delay: 600
                }
            }

            RowLayout {
                Layout.fillWidth: true
                Layout.preferredHeight: 44
                visible: win.voiceAvailable
                spacing: 10
                Label {
                    text: "Annonce vocale"
                    color: theme.text
                    font.pixelSize: 15
                    Layout.fillWidth: true
                }
                Switch {
                    id: voiceSwitch
                    checked: settings.voice
                    focusPolicy: Qt.NoFocus
                    indicator: Rectangle {
                        implicitWidth: 44; implicitHeight: 24
                        x: voiceSwitch.width - width - voiceSwitch.rightPadding
                        y: (voiceSwitch.height - height) / 2
                        radius: height / 2
                        color: voiceSwitch.checked ? theme.work : theme.track
                        Behavior on color { ColorAnimation { duration: 120 } }
                        Rectangle {
                            width: 18; height: 18; radius: 9
                            y: 3
                            x: voiceSwitch.checked ? parent.width - width - 3 : 3
                            color: voiceSwitch.checked ? theme.bg : theme.text
                            Behavior on x { NumberAnimation { duration: 120 } }
                        }
                    }
                    onToggled: {
                        settings.voice = checked
                        if (!checked) win.stopVoice()
                        voicePrepare.restart()
                    }
                }
            }
        }
    }

    // ---- Ligne d'étape : ⋮⋮ ●  Libellé  type ……… 0:50 -----------------------
    // Clic : édition. Poignée : glisser pour déplacer.
    component StepRow: Item {
        id: wrapper
        required property int index
        required property string label
        required property string type
        required property int seconds

        width: ListView.view.width
        height: 44

        // Une ligne glissée au-dessus de celle-ci prend sa place.
        DropArea {
            anchors.fill: parent
            onEntered: (drag) => {
                const from = drag.source.dragIndex
                if (from !== wrapper.index)
                    stepModel.move(from, wrapper.index, 1)
            }
        }

        Rectangle {
            id: row
            property int dragIndex: wrapper.index
            width: wrapper.width
            height: wrapper.height
            anchors.left: parent.left
            anchors.verticalCenter: parent.verticalCenter
            radius: 6
            color: handle.drag.active ? theme.surface : rowMouse.containsMouse ? theme.hover : "transparent"

            Drag.active: handle.drag.active
            Drag.source: row
            Drag.hotSpot.x: width / 2
            Drag.hotSpot.y: height / 2

            // Pendant le glissement, la ligne quitte sa place dans la liste
            // et suit la souris.
            states: State {
                when: handle.drag.active
                ParentChange { target: row; parent: stepList }
                AnchorChanges { target: row; anchors.left: undefined; anchors.verticalCenter: undefined }
                PropertyChanges { target: row; z: 10 }
            }

            // Séparateur sous la ligne
            Rectangle {
                anchors.bottom: parent.bottom
                anchors.left: parent.left
                anchors.right: parent.right
                height: 1
                color: theme.line
                visible: !handle.drag.active && wrapper.index < stepModel.count - 1
            }

            MouseArea {
                id: rowMouse
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: editor.openEdit(wrapper.index)
            }

            RowLayout {
                anchors.fill: parent
                anchors.rightMargin: 8
                spacing: 10

                // Poignée (six points)
                Item {
                    Layout.preferredWidth: 24
                    Layout.fillHeight: true
                    opacity: win.sessionActive ? 0.25 : (rowMouse.containsMouse || handle.containsMouse || handle.drag.active ? 1 : 0.5)

                    Grid {
                        anchors.centerIn: parent
                        columns: 2
                        spacing: 3
                        Repeater {
                            model: 6
                            Rectangle { width: 3; height: 3; radius: 1.5; color: theme.muted }
                        }
                    }
                    MouseArea {
                        id: handle
                        anchors.fill: parent
                        enabled: !win.sessionActive
                        hoverEnabled: true
                        cursorShape: drag.active ? Qt.ClosedHandCursor : Qt.OpenHandCursor
                        drag.target: row
                        drag.axis: Drag.YAxis
                        drag.minimumY: 0
                        drag.maximumY: stepList.height - row.height
                        onReleased: { row.Drag.drop(); win.stepsEdited() }
                    }
                }

                Rectangle {
                    width: 10; height: 10; radius: 5
                    color: win.colorOf(wrapper.type)
                }

                Label {
                    text: wrapper.label !== "" ? wrapper.label : win.typeName(wrapper.type)
                    color: theme.text
                    font.pixelSize: 15
                    elide: Text.ElideRight
                    Layout.fillWidth: true
                }

                Label {
                    // Type rappelé seulement s'il diffère du libellé
                    visible: wrapper.label !== "" && wrapper.label !== win.typeName(wrapper.type)
                    text: win.typeName(wrapper.type)
                    color: theme.muted
                    font.pixelSize: 13
                }

                Label {
                    text: wrapper.seconds > 0 ? win.fmt(wrapper.seconds * 1000) : "sautée"
                    color: wrapper.seconds > 0 ? theme.text : theme.muted
                    font.pixelSize: 15
                    font.features: { "tnum": 1 }
                    Layout.preferredWidth: 52
                    horizontalAlignment: Text.AlignRight
                }
            }
        }
    }

    component SectionTitle: Label {
        Layout.fillWidth: true
        Layout.bottomMargin: 4
        color: theme.muted
        font.pixelSize: 12
        font.weight: Font.DemiBold
        font.capitalization: Font.AllUppercase
        font.letterSpacing: 1
    }

    // Bouton texte, sans cadre.
    component FlatButton: Button {
        id: fb
        property color tint: theme.text
        property bool primary: false
        flat: true
        focusPolicy: Qt.NoFocus
        implicitHeight: 36
        leftPadding: 14
        rightPadding: 14
        contentItem: Label {
            text: fb.text
            color: fb.primary ? theme.bg : fb.tint
            opacity: fb.enabled ? 1 : 0.4
            font.pixelSize: 14
            font.weight: fb.primary ? Font.DemiBold : Font.Normal
            horizontalAlignment: Text.AlignHCenter
            verticalAlignment: Text.AlignVCenter
        }
        background: Rectangle {
            radius: 6
            color: fb.primary ? (fb.down ? Qt.darker(theme.work, 1.2) : fb.hovered ? Qt.lighter(theme.work, 1.1) : theme.work)
                 : fb.down ? theme.track : fb.hovered ? theme.hover : "transparent"
        }
    }

    // ---- Édition d'une étape (fenêtre modale) ----------------------------
    Popup {
        id: editor
        modal: true
        focus: true
        anchors.centerIn: Overlay.overlay
        width: Math.min(win.width - 40, 400)
        padding: 20
        closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutside

        property int editIndex: -1      // -1 : nouvelle étape
        property string draftType: "work"

        function openEdit(i) {
            const s = stepModel.get(i)
            editIndex = i
            labelField.text = s.label
            draftType = s.type
            durationSpin.value = s.seconds
            open()
        }
        function openNew() {
            editIndex = -1
            labelField.text = ""
            draftType = "work"
            durationSpin.value = 30
            open()
        }
        function save() {
            durationSpin.commit()
            const step = { label: labelField.text.trim(), type: draftType, seconds: durationSpin.value }
            if (editIndex < 0) {
                stepModel.append(step)
                stepList.positionViewAtEnd()
            } else {
                stepModel.set(editIndex, step)
            }
            win.stepsEdited()
            close()
        }
        function remove() {
            stepModel.remove(editIndex)
            win.stepsEdited()
            close()
        }

        onOpened: labelField.forceActiveFocus()

        Overlay.modal: Rectangle { color: "#99000000" }
        background: Rectangle { radius: 12; color: theme.surface }

        contentItem: ColumnLayout {
            spacing: 14

            Label {
                text: editor.editIndex < 0 ? "Nouvelle étape" : "Modifier l'étape"
                color: theme.text
                font.pixelSize: 17
                font.weight: Font.DemiBold
            }

            Label { text: "Libellé"; color: theme.muted; font.pixelSize: 13 }
            TextField {
                id: labelField
                Layout.fillWidth: true
                Layout.topMargin: -8
                placeholderText: win.typeName(editor.draftType)
                font.pixelSize: 15
                selectByMouse: true
                onAccepted: editor.save()
            }

            Label { text: "Type"; color: theme.muted; font.pixelSize: 13 }
            GridLayout {
                Layout.fillWidth: true
                Layout.topMargin: -8
                columns: 2
                rowSpacing: 6
                columnSpacing: 6
                Repeater {
                    model: win.types
                    delegate: Button {
                        id: typeBtn
                        required property var modelData
                        readonly property bool selected: editor.draftType === modelData.key
                        Layout.fillWidth: true
                        implicitHeight: 38
                        focusPolicy: Qt.NoFocus
                        onClicked: editor.draftType = modelData.key
                        contentItem: RowLayout {
                            spacing: 8
                            Item { Layout.fillWidth: true }
                            Rectangle { width: 10; height: 10; radius: 5; color: win.colorOf(typeBtn.modelData.key) }
                            Label {
                                text: typeBtn.modelData.name
                                color: theme.text
                                font.pixelSize: 14
                            }
                            Item { Layout.fillWidth: true }
                        }
                        background: Rectangle {
                            radius: 6
                            color: typeBtn.selected ? Qt.alpha(win.colorOf(typeBtn.modelData.key), 0.18)
                                 : typeBtn.hovered ? theme.hover : theme.bg
                            border.width: typeBtn.selected ? 1.5 : 0
                            border.color: win.colorOf(typeBtn.modelData.key)
                        }
                    }
                }
            }

            Label { text: "Durée"; color: theme.muted; font.pixelSize: 13 }
            RowLayout {
                Layout.topMargin: -8
                spacing: 10
                SpinBox {
                    id: durationSpin
                    from: 0
                    to: 60 * 60
                    stepSize: 5
                    editable: true
                    implicitWidth: 150
                    font.pixelSize: 15
                    font.features: { "tnum": 1 }
                    textFromValue: (v) => win.fmt(v * 1000)
                    valueFromText: (t) => {
                        const parts = t.split(":").map(x => parseInt(x, 10) || 0)
                        return parts.length > 1 ? parts[0] * 60 + parts[1] : parts[0]
                    }
                    validator: RegularExpressionValidator { regularExpression: /^\d{1,2}(:\d{0,2})?$/ }
                    // Valide une saisie au clavier pas encore confirmée.
                    function commit() {
                        if (contentItem && contentItem.text !== undefined)
                            value = valueFromText(contentItem.text, locale)
                    }
                    Keys.onReturnPressed: editor.save()
                    Keys.onEnterPressed: editor.save()
                }
                Label {
                    text: durationSpin.value === 0 ? "étape sautée" : "m:ss"
                    color: theme.muted
                    font.pixelSize: 13
                }
            }

            // Boutons : Supprimer à gauche ; Annuler puis l'action principale
            // tout à droite.
            RowLayout {
                Layout.fillWidth: true
                Layout.topMargin: 6
                spacing: 8
                FlatButton {
                    text: "Supprimer"
                    tint: theme.danger
                    visible: editor.editIndex >= 0
                    enabled: !win.sessionActive && stepModel.count > 1
                    onClicked: editor.remove()
                }
                Item { Layout.fillWidth: true }
                FlatButton { text: "Annuler"; onClicked: editor.close() }
                FlatButton {
                    text: editor.editIndex < 0 ? "Ajouter" : "Enregistrer"
                    primary: true
                    onClicked: editor.save()
                }
            }
        }
    }
}
