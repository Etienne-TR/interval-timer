import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import QtQuick.Shapes
import QtMultimedia
import QtCore

ApplicationWindow {
    id: win
    width: 540
    height: 780
    minimumWidth: 460
    minimumHeight: 620
    visible: true
    title: "Minuteur fractionné"
    color: theme.bg

    QtObject {
        id: theme
        readonly property color bg: "#1e2127"
        readonly property color surface: "#282c34"
        readonly property color raised: "#31363f"
        readonly property color track: "#3a3f4b"
        readonly property color text: "#e8eaed"
        readonly property color muted: "#9aa0a6"
        readonly property color danger: "#f87171"
        readonly property color prep: "#fbbf24"
        readonly property color work: "#4ade80"
        readonly property color trans: "#c084fc"
        readonly property color rest: "#60a5fa"
    }

    // Couleurs des contrôles (style Basic) : champs, listes déroulantes, compteurs.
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
        light: theme.raised
        midlight: theme.raised
        mid: theme.track
        dark: theme.muted
    }

    // ---- Types d'étape -----------------------------------------------------
    // Préparation : jouée seulement à la première répétition, sans bip (elle
    // démarre avec le clic). Travail, transition, récupération : un bip
    // chacun au début de l'étape.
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

    // ---- Réglages (gardés d'un lancement à l'autre) ----------------------
    Settings {
        id: settings
        location: StandardPaths.writableLocation(StandardPaths.GenericConfigLocation) + "/interval-timer.ini"
        property string steps: ""      // étapes d'une répétition, en JSON
        property int rounds: 4         // nombre de répétitions (0 = sans fin)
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
                label: String(s.label ?? typeName(s.type)),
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

    // À appeler après chaque modification de la liste.
    function stepsEdited() {
        saveSteps()
        if (phase === "idle")
            preview()
    }

    function addStep() {
        stepModel.append({ label: "Travail", type: "work", seconds: 30 })
        stepsEdited()
        stepList.positionViewAtEnd()
    }

    Component.onCompleted: { loadSteps(); reset() }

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
        curLabel = s.label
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
        showStep(seq[pos])
        endTime = startAt + phaseMs
        remainingMs = phaseMs
        if (curType === "work") workSound.play()
        else if (curType === "trans") transSound.play()
        else if (curType === "rest") restSound.play()
    }

    function finish() {
        phase = "done"
        running = false
        remainingMs = 0
        doneSound.play()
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

    function fmt(ms) {
        const s = Math.ceil(ms / 1000)
        const m = Math.floor(s / 60)
        const r = s % 60
        return m + ":" + (r < 10 ? "0" : "") + r
    }

    function centerLabel() {
        if (phase === "idle") return stepModel.count && phaseMs > 0 ? "Prêt" : "Aucune étape"
        if (phase === "done") return "Terminé"
        return curLabel
    }

    // Répétitions terminées : celles d'avant la répétition en cours, ou
    // toutes une fois la séance finie.
    readonly property int roundsDone: phase === "done" ? round : Math.max(0, round - 1)

    function cycleText() {
        if (phase === "idle")
            return settings.rounds > 0 ? settings.rounds + " répétitions" : "Répétitions sans fin"
        const n = roundsDone
        const word = n > 1 ? "faites" : "faite"
        return settings.rounds > 0 ? n + " / " + settings.rounds + " " + (settings.rounds > 1 ? "faites" : "faite")
                                   : n + " " + word
    }

    // Raccourcis : Espace = lecture / pause, R = remise à zéro (sans effet
    // pendant la saisie dans un champ, qui garde ces touches).
    Shortcut { sequence: "Space"; onActivated: win.toggle() }
    Shortcut { sequence: "R"; onActivated: win.reset() }
    Shortcut { sequence: StandardKey.Quit; onActivated: Qt.quit() }

    // Un clic hors des champs leur retire le focus (Espace redevient Lecture).
    TapHandler { onTapped: win.contentItem.forceActiveFocus() }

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

        // Étapes d'une répétition
        Rectangle {
            Layout.fillWidth: true
            implicitHeight: stepsCol.implicitHeight + 16
            radius: 12
            color: theme.surface

            ColumnLayout {
                id: stepsCol
                anchors.fill: parent
                anchors.margins: 8
                spacing: 6

                ListView {
                    id: stepList
                    Layout.fillWidth: true
                    Layout.preferredHeight: contentHeight
                    Layout.maximumHeight: 6 * 46        // au-delà, la liste défile
                    clip: true
                    spacing: 6
                    model: stepModel
                    interactive: contentHeight > height
                    boundsBehavior: Flickable.StopAtBounds
                    ScrollBar.vertical: ScrollBar { policy: stepList.interactive ? ScrollBar.AsNeeded : ScrollBar.AlwaysOff }

                    moveDisplaced: Transition { NumberAnimation { property: "y"; duration: 140; easing.type: Easing.OutQuad } }
                    displaced: Transition { NumberAnimation { property: "y"; duration: 140; easing.type: Easing.OutQuad } }

                    delegate: StepRow { }
                }

                // Ajout d'une étape (verrouillé pendant une séance, comme le
                // déplacement et la suppression)
                Button {
                    id: addBtn
                    Layout.fillWidth: true
                    implicitHeight: 36
                    flat: true
                    focusPolicy: Qt.NoFocus
                    enabled: !win.sessionActive
                    text: "+  Ajouter une étape"
                    onClicked: win.addStep()
                    contentItem: Label {
                        text: addBtn.text
                        color: theme.muted
                        opacity: addBtn.enabled ? 1 : 0.4
                        font.pixelSize: 14
                        horizontalAlignment: Text.AlignHCenter
                        verticalAlignment: Text.AlignVCenter
                    }
                    background: Rectangle {
                        radius: 8
                        color: addBtn.hovered ? theme.raised : "transparent"
                        border.color: theme.track
                        border.width: 1
                    }
                }
            }
        }

        // Nombre de répétitions (à part des étapes)
        Rectangle {
            Layout.fillWidth: true
            implicitHeight: roundsRow.implicitHeight + 16
            radius: 12
            color: theme.surface

            RowLayout {
                id: roundsRow
                anchors.fill: parent
                anchors.leftMargin: 14
                anchors.rightMargin: 8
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
                    onValueModified: { settings.rounds = value; if (win.phase === "idle") win.preview() }
                    textFromValue: (v) => v === 0 ? "∞" : String(v)
                    valueFromText: (t) => t === "∞" ? 0 : (parseInt(t, 10) || 0)
                    validator: RegularExpressionValidator { regularExpression: /^(\d{1,2}|∞)$/ }
                    ToolTip.visible: hovered
                    ToolTip.text: "0 = sans fin"
                    ToolTip.delay: 600
                }
            }
        }
    }

    // ---- Ligne d'étape : [poignée] ● [libellé] [type ▾] [− 0:30 +] [×] ----
    // Glisser la poignée pour déplacer la ligne.
    component StepRow: Item {
        id: wrapper
        required property int index
        required property string label
        required property string type
        required property int seconds

        width: ListView.view.width
        height: 40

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
            id: card
            property int dragIndex: wrapper.index
            width: wrapper.width
            height: wrapper.height
            anchors.left: parent.left
            anchors.verticalCenter: parent.verticalCenter
            radius: 8
            color: handle.drag.active ? theme.track : theme.raised
            border.color: handle.drag.active ? win.colorOf(wrapper.type) : "transparent"

            Drag.active: handle.drag.active
            Drag.source: card
            Drag.hotSpot.x: width / 2
            Drag.hotSpot.y: height / 2

            // Pendant le glissement, la ligne quitte sa place dans la liste
            // et suit la souris.
            states: State {
                when: handle.drag.active
                ParentChange { target: card; parent: stepList }
                AnchorChanges { target: card; anchors.left: undefined; anchors.verticalCenter: undefined }
                PropertyChanges { target: card; z: 10 }
            }

            RowLayout {
                anchors.fill: parent
                anchors.leftMargin: 2
                anchors.rightMargin: 4
                spacing: 8

                // Poignée (six points)
                Item {
                    Layout.preferredWidth: 22
                    Layout.fillHeight: true
                    opacity: win.sessionActive ? 0.25 : 1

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
                        cursorShape: drag.active ? Qt.ClosedHandCursor : Qt.OpenHandCursor
                        drag.target: card
                        drag.axis: Drag.YAxis
                        drag.minimumY: 0
                        drag.maximumY: stepList.height - card.height
                        onPressed: win.contentItem.forceActiveFocus()
                        onReleased: { card.Drag.drop(); win.stepsEdited() }
                    }
                }

                Rectangle {
                    width: 10; height: 10; radius: 5
                    color: win.colorOf(wrapper.type)
                }

                TextField {
                    id: labelField
                    Layout.fillWidth: true
                    Layout.minimumWidth: 60
                    text: wrapper.label
                    placeholderText: win.typeName(wrapper.type)
                    font.pixelSize: 14
                    selectByMouse: true
                    onAccepted: win.contentItem.forceActiveFocus()
                    onEditingFinished: if (text !== wrapper.label) {
                        stepModel.setProperty(wrapper.index, "label", text)
                        win.stepsEdited()
                    }
                }

                ComboBox {
                    id: typeBox
                    Layout.preferredWidth: 140
                    model: win.types
                    textRole: "name"
                    valueRole: "key"
                    focusPolicy: Qt.NoFocus
                    currentIndex: Math.max(0, win.typeKeys.indexOf(wrapper.type))
                    font.pixelSize: 14
                    onActivated: {
                        const old = wrapper.type
                        if (currentValue === old) return
                        // Libellé encore égal au nom de l'ancien type : il suit.
                        if (wrapper.label === win.typeName(old) || wrapper.label === "")
                            stepModel.setProperty(wrapper.index, "label", win.typeName(currentValue))
                        stepModel.setProperty(wrapper.index, "type", currentValue)
                        win.stepsEdited()
                    }
                }

                DurationSpin {
                    value: wrapper.seconds
                    onValueModified: {
                        stepModel.setProperty(wrapper.index, "seconds", value)
                        win.stepsEdited()
                    }
                }

                // Suppression
                ToolButton {
                    id: delBtn
                    implicitWidth: 28; implicitHeight: 28
                    focusPolicy: Qt.NoFocus
                    enabled: !win.sessionActive && stepModel.count > 1
                    onClicked: { stepModel.remove(wrapper.index); win.stepsEdited() }
                    ToolTip.visible: hovered
                    ToolTip.text: "Supprimer l'étape"
                    ToolTip.delay: 600
                    contentItem: Label {
                        text: "×"
                        font.pixelSize: 20
                        color: delBtn.hovered ? theme.danger : theme.muted
                        opacity: delBtn.enabled ? 1 : 0.3
                        horizontalAlignment: Text.AlignHCenter
                        verticalAlignment: Text.AlignVCenter
                    }
                    background: Rectangle {
                        radius: 6
                        color: delBtn.hovered ? theme.track : "transparent"
                    }
                }
            }
        }
    }

    // Durée en secondes, affichée m:ss, par pas de 5 s (0 = étape sautée).
    component DurationSpin: SpinBox {
        from: 0
        to: 60 * 60
        stepSize: 5
        editable: true
        implicitWidth: 130
        font.pixelSize: 14
        font.features: { "tnum": 1 }
        textFromValue: (v) => win.fmt(v * 1000)
        valueFromText: (t) => {
            const parts = t.split(":").map(x => parseInt(x, 10) || 0)
            return parts.length > 1 ? parts[0] * 60 + parts[1] : parts[0]
        }
        validator: RegularExpressionValidator { regularExpression: /^\d{1,2}(:\d{0,2})?$/ }
    }
}
