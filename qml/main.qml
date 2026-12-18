import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import QtQuick.Shapes
import QtQuick.Effects
import QtMultimedia
import QtCore

ApplicationWindow {
    id: win
    width: 920
    height: 640
    minimumWidth: 400
    minimumHeight: 520
    visible: true
    title: "Minuteur fractionné"
    color: theme.bg

    // ---- Couleurs ------------------------------------------------------------
    // Interface : couleurs du thème du système (sous Noctalia :
    // ~/.config/kdeglobals, lu par Qt via le thème « kde », mis à jour en
    // direct), neutres tirées du fond et du texte, accent pour les boutons
    // principaux. Types d'étape : couleurs fixes, indépendantes du thème,
    // réglables dans « Couleurs » (par défaut, une variante plus foncée
    // sur fond clair pour rester lisible).
    SystemPalette { id: sys; colorGroup: SystemPalette.Active }
    function mix(a, b, t) {
        return Qt.rgba(a.r + (b.r - a.r) * t, a.g + (b.g - a.g) * t, a.b + (b.b - a.b) * t, 1)
    }

    QtObject {
        id: theme
        readonly property bool dark: sys.window.hslLightness < 0.5
        readonly property color bg: sys.window
        readonly property color text: sys.windowText
        readonly property color surface: win.mix(bg, text, dark ? 0.06 : 0.04)
        readonly property color hover: win.mix(bg, text, 0.05)
        readonly property color line: win.mix(bg, text, 0.09)
        readonly property color track: win.mix(bg, text, dark ? 0.16 : 0.12)
        readonly property color muted: win.mix(text, bg, 0.42)
        readonly property color danger: dark ? "#f87171" : "#dc2626"

        // Accent du thème (couleur de sélection) : boutons principaux
        readonly property color accent: sys.highlight
        readonly property color onAccent: sys.highlightedText

        // Couleurs de type : réglage, sinon couleur par défaut
        function typeColor(custom, fallbackDark, fallbackLight) {
            return custom !== "" ? custom : dark ? fallbackDark : fallbackLight
        }
        readonly property var defaults: ({
            prep: typeColor("", "#fbbf24", "#d97706"), work: typeColor("", "#4ade80", "#16a34a"),
            rest: typeColor("", "#60a5fa", "#2563eb") })
        readonly property color work: settings.colorWork || defaults.work
        readonly property color rest: settings.colorRest || defaults.rest
        readonly property color prep: settings.colorPrep || defaults.prep
        // Picto ou texte posé sur une couleur : foncé sur couleur claire
        function onColor(c) {
            const l = 0.2126 * c.r + 0.7152 * c.g + 0.0722 * c.b
            return l > 0.5 ? "#1e2127" : "#ffffff"
        }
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
        highlight: theme.accent
        highlightedText: theme.onAccent
        placeholderText: theme.muted
        light: theme.surface
        midlight: theme.surface
        mid: theme.track
        dark: theme.muted
    }

    // ---- Types d'étape -----------------------------------------------------
    // La couleur et le son dépendent du type. Préparation : jouée seulement à
    // la première répétition de son bloc, sans bip.
    readonly property var types: [
        { key: "prep", name: "Préparation" },
        { key: "work", name: "Travail" },
        { key: "rest", name: "Récupération" }
    ]
    readonly property var typeKeys: types.map(t => t.key)
    function typeName(k) { return (types.find(t => t.key === k) || types[1]).name }
    function colorOf(k) {
        return ({ prep: theme.prep, work: theme.work, rest: theme.rest })[k] ?? theme.work
    }
    function labelOf(s) { return s.label !== "" ? s.label : typeName(s.type) }

    // ---- Réglages (gardés d'un lancement à l'autre) ----------------------
    Settings {
        id: settings
        location: StandardPaths.writableLocation(StandardPaths.GenericConfigLocation) + "/interval-timer.ini"
        property string blocks: ""     // blocs de la séance, en JSON
        property string savedBlocks: "" // blocs gardés : [{ name, rounds, prep, steps }], en JSON
        property string library: ""    // anciennes séances enregistrées, lues une fois
        property bool voice: true      // annonces vocales
        property bool sounds: true     // bips de début d'étape et de fin
        property real volume: 1        // curseur du volume des bips (0 à 1)
        property real voiceVolume: 1  // curseur du volume de la voix (0 à 1)
        // Couleurs de type choisies ("" : couleur par défaut)
        property string colorPrep: ""
        property string colorWork: ""
        property string colorRest: ""
        property string palette: ""    // nom de la palette choisie
    }

    // Séance = suite de blocs { name, rounds (1 à 99), prep, steps }, chaque
    // bloc ayant sa préparation (secondes, jouée une fois avant la première
    // répétition ; 0 : aucune) et sa liste d'étapes { label, type, seconds }.
    // Jeu d'une ligne ou d'un bloc glissé au-delà des bouts de sa liste : même
    // seul ou au bord, il bouge, et montre qu'il se glisse.
    readonly property int dragPlay: 8
    readonly property int holdDelay: 400   // appui prolongé : soulève
    ListModel { id: blockModel }

    function stepsOf(b) { return blockModel.get(b).steps }
    // Étape d'indice i du bloc b ; i < 0 : sa préparation.
    function stepAt(b, i) {
        return i < 0 ? { label: "", type: "prep", seconds: blockModel.get(b).prep }
                     : stepsOf(b).get(i)
    }
    readonly property bool multiBlock: blockModel.count > 1

    // Ancien format (une liste d'étapes et un nombre de répétitions, ou les
    // réglages fixes d'avant) : repris dans un seul bloc « Circuit ».
    function legacyBlocks() {
        const old = (k, d) => { const v = settings.value(k, d); return v === undefined ? d : v }
        let steps = null
        try { steps = JSON.parse(old("steps", "")) } catch (e) { }
        if (!Array.isArray(steps) || steps.length === 0) {
            const n = (k, d) => Number(old(k, d))
            const work = n("workSeconds", 50)
            const work2 = n("work2Seconds", 0), trans = n("transSeconds", 0)
            const rest = n("restSeconds", 90)
            steps = []
            steps.push({ label: work2 > 0 ? "Travail 1" : "Travail", type: "work", seconds: work })
            if (trans > 0) steps.push({ label: "Transition", type: "prep", seconds: trans })
            if (work2 > 0) {
                steps.push({ label: "Travail 2", type: "work", seconds: work2 })
                if (trans > 0) steps.push({ label: "Transition", type: "prep", seconds: trans })
            }
            steps.push({ label: "Récupération", type: "rest", seconds: rest })
        }
        return [{ name: "Circuit", rounds: Number(old("rounds", 4)) || 1,
                  prep: Number(old("prepSeconds", 20)) || 0, steps: steps }]
    }

    function cleanStep(s) {
        return {
            label: String(s.label ?? ""),
            // L'ancien type « transition » est devenu une préparation
            type: s.type === "trans" ? "prep" : typeKeys.includes(s.type) ? s.type : "work",
            seconds: Math.max(0, Number(s.seconds) || 0)
        }
    }

    // Anciens blocs : leur première étape de type préparation (jouée une
    // seule fois, à la première répétition) devient la préparation du bloc.
    function migrateBlock(b) {
        const steps = Array.isArray(b.steps) ? b.steps.slice() : []
        let prep = Number(b.prep)
        if (b.prep === undefined) {
            prep = 0
            if (steps.length > 0 && steps[0].type === "prep")
                prep = Number(steps.shift().seconds) || 0
        }
        return { name: b.name, rounds: b.rounds, prep: Math.max(0, prep || 0), steps: steps }
    }

    function loadBlocks() {
        let list = null
        try { list = JSON.parse(settings.blocks) } catch (e) { }
        if (!Array.isArray(list) || list.length === 0)
            list = legacyBlocks()
        setBlocks(list)
    }

    // Remplace les blocs de la séance (liste venue du JSON, nettoyée ici).
    function setBlocks(list) {
        blockModel.clear()
        for (const raw of list) {
            const b = migrateBlock(raw)
            const steps = b.steps.map(cleanStep)
            if (steps.length === 0)
                steps.push(cleanStep({ type: "work", seconds: 30 }))
            blockModel.append({
                name: String(b.name ?? ""),
                // (anciens blocs « sans fin », à 0 : une répétition)
                rounds: Math.max(1, Math.min(99, Number(b.rounds) || 1)),
                prep: b.prep,
                steps: steps
            })
        }
        saveBlocks()
    }

    function saveBlocks() {
        settings.blocks = JSON.stringify(blocksList())
    }

    function blocksList() {
        const list = []
        for (let b = 0; b < blockModel.count; b++) {
            const blk = blockModel.get(b)
            const steps = []
            for (let i = 0; i < blk.steps.count; i++) {
                const s = blk.steps.get(i)
                steps.push({ label: s.label, type: s.type, seconds: s.seconds })
            }
            list.push({ name: blk.name, rounds: blk.rounds, prep: blk.prep, steps: steps })
        }
        return list
    }

    // ---- Blocs gardés ------------------------------------------------------
    // Bibliothèque de blocs, un par nom. Un bloc gardé suit les
    // modifications faites à ce bloc dans la séance.
    property var savedBlocks: []
    function loadSavedBlocks() {
        let list = null
        try { list = JSON.parse(settings.savedBlocks) } catch (e) { }
        if (Array.isArray(list))
            savedBlocks = list.map(b => blockEntry(b.name, b.rounds, b.prep, b.steps))
        else
            storeSavedBlocks(blocksFromSessions())
    }
    // Reprise des séances enregistrées : leurs blocs, sans les doublons.
    function blocksFromSessions() {
        let sessions = []
        try { sessions = JSON.parse(settings.library) } catch (e) { }
        const out = []
        for (const x of (Array.isArray(sessions) ? sessions : [])) {
            const blocks = x && Array.isArray(x.blocks) ? x.blocks : []
            blocks.forEach((raw, i) => {
                const b = migrateBlock(raw)
                const own = String(b.name ?? "").trim()
                const base = own !== "" ? own : String(x.name ?? "Séance").trim() + " " + (i + 1)
                const entry = blockEntry(base, b.rounds, b.prep, b.steps)
                const same = e => JSON.stringify([e.rounds, e.prep, e.steps])
                                  === JSON.stringify([entry.rounds, entry.prep, entry.steps])
                let n = 1, j
                while ((j = out.findIndex(e => e.name.toLowerCase() === entry.name.toLowerCase())) >= 0
                       && !same(out[j]))
                    entry.name = base + " (" + (++n) + ")"
                if (j < 0) out.push(entry)
            })
        }
        return out
    }
    function blockEntry(name, rounds, prep, steps) {
        return { name: name, rounds: Math.max(1, Math.min(99, Number(rounds) || 1)),
                 prep: Number(prep) || 0, steps: steps.map(cleanStep) }
    }
    function storeSavedBlocks(list) {
        list.sort((a, b) => a.name.localeCompare(b.name))
        savedBlocks = list
        settings.savedBlocks = JSON.stringify(list)
    }
    function findSavedBlock(name) {
        const k = name.trim().toLowerCase()
        return savedBlocks.findIndex(x => x.name.toLowerCase() === k)
    }
    // Met le bloc sous son nom ; « oldName » : son nom précédent, retiré.
    function keepBlock(entry, oldName) {
        const list = savedBlocks.slice()
        const old = findSavedBlock(oldName)
        if (old >= 0) list.splice(old, 1)
        const k = entry.name.toLowerCase()
        const i = list.findIndex(x => x.name.toLowerCase() === k)
        if (i >= 0) list[i] = entry
        else list.push(entry)
        storeSavedBlocks(list)
    }
    // Reporte dans la bibliothèque les blocs gardés qui viennent de changer
    // (par rapport à la séance enregistrée juste avant). Un bloc qui
    // arrive dans la séance ne remplace rien.
    function syncSavedBlocks() {
        let before = []
        try { before = JSON.parse(settings.blocks) } catch (e) { }
        const after = blocksList()
        const was = before.map(x => JSON.stringify(x)), is = after.map(x => JSON.stringify(x))
        for (const b of after) {
            // Modifié : nouveau contenu, à la place d'une version disparue
            if (b.name !== "" && findSavedBlock(b.name) >= 0 && !was.includes(JSON.stringify(b))
                && before.some(a => a.name === b.name && !is.includes(JSON.stringify(a))))
                keepBlock(b, b.name)
        }
    }
    // Nom libre dans la bibliothèque, à partir de « base ».
    function freeBlockName(base) {
        let name = base, n = 1
        while (findSavedBlock(name) >= 0)
            name = base + " " + (++n)
        return name
    }
    function forgetBlock(i) {
        const list = savedBlocks.slice()
        list.splice(i, 1)
        storeSavedBlocks(list)
    }
    // Ajoute à la séance une copie des blocs gardés, dans l'ordre donné.
    function addSavedBlocks(names) {
        for (const name of names) {
            const i = findSavedBlock(name)
            if (i >= 0)
                blockModel.append(JSON.parse(JSON.stringify(savedBlocks[i])))
        }
        edited()
    }
    // Durée totale d'une liste de blocs (texte), sans toucher au modèle.
    function blocksDurationText(list) {
        let sec = 0
        for (const b of list) {
            const steps = (b.steps || []).filter(s => s.seconds > 0)
            if (steps.length === 0) continue
            const n = Math.max(1, Number(b.rounds) || 1)
            sec += Number(b.prep) || 0
            for (const s of steps)
                sec += s.seconds * n
        }
        return fmt(sec * 1000)
    }

    // Durée d'un bloc (préparation + répétitions), en ms.
    function blockDurationMs(b) {
        if (!blockModel.get(b)) return 0
        let ms = 0
        for (let r = 1; r <= blockRounds(b); r++)
            for (const i of sequenceFor(b, r))
                ms += stepAt(b, i).seconds * 1000
        return ms
    }

    // À appeler après chaque modification des blocs ou des étapes.
    property int editsVersion: 0    // fait recalculer le temps total
    function edited() {
        syncSavedBlocks()
        saveBlocks()
        editsVersion++
        if (phase === "idle")
            preview()
        voicePrepare.restart()
    }

    Component.onCompleted: { loadSavedBlocks(); loadBlocks(); editsVersion++; reset(); voicePrepare.restart() }

    // ---- Déroulement -------------------------------------------------------
    // phase : "idle" (prêt), "run" (séance en cours, en marche ou en pause)
    // ou "done" (séance finie).
    property string phase: "idle"
    property bool running: false
    property int block: 0           // bloc en cours
    property int round: 0           // répétition en cours dans ce bloc
    property var seq: []            // indices des étapes jouées dans cette répétition
    property int seqPos: 0          // position dans seq
    property string curType: "work"
    property string curLabel: ""
    property real phaseMs: 0        // durée de l'étape en cours
    property real remainingMs: 0    // temps restant
    property real endTime: 0        // horodatage de fin (si running)
    property real elapsedBaseMs: 0  // durée des étapes déjà terminées

    readonly property bool sessionActive: phase === "run"
    readonly property color phaseColor: colorOf(curType)
    // Avancement de l'étape en cours (0 au début, 1 à la fin)
    readonly property real fraction: phase === "done" ? 1
        : phaseMs > 0 ? Math.max(0, Math.min(1, 1 - remainingMs / phaseMs)) : 0
    readonly property real elapsedMs: phase === "idle" ? 0
        : elapsedBaseMs + (phase === "run" ? Math.max(0, phaseMs - remainingMs) : 0)
    // Temps total de la séance
    readonly property real totalMs: { editsVersion; return computeTotal() }

    function blockRounds(b) { return blockModel.get(b).rounds }
    function isLastRoundOf(b, r) { return r >= blockRounds(b) }
    function blockPlayable(b) {
        const steps = stepsOf(b)
        for (let i = 0; i < steps.count; i++)
            if (steps.get(i).seconds > 0)
                return true
        return false
    }

    // Étapes jouées à la répétition r du bloc b (-1 : sa préparation) : les
    // étapes à 0 sont sautées, la préparation du bloc n'est jouée qu'avant
    // sa première répétition.
    function sequenceFor(b, r) {
        const steps = stepsOf(b)
        const idx = []
        for (let i = 0; i < steps.count; i++) {
            const s = steps.get(i)
            if (s.seconds <= 0)
                continue
            idx.push(i)
        }
        if (r === 1 && idx.length && blockModel.get(b).prep > 0)
            idx.unshift(-1)
        return idx
    }

    function computeTotal() {
        let ms = 0
        for (let b = 0; b < blockModel.count; b++)
            ms += blockDurationMs(b)
        return ms
    }

    function showStep(b, i) {
        const s = stepAt(b, i)
        curType = s.type
        curLabel = labelOf(s)
        phaseMs = s.seconds * 1000
    }

    // Premier bloc jouable à partir de b (ou -1).
    function nextPlayable(b) {
        for (let k = b; k < blockModel.count; k++)
            if (sequenceFor(k, 1).length)
                return k
        return -1
    }

    // État affiché avant le départ : la première étape jouée.
    function preview() {
        const b = nextPlayable(0)
        if (b >= 0) {
            showStep(b, sequenceFor(b, 1)[0])
        } else {
            curType = "work"
            curLabel = ""
            phaseMs = 0
        }
        remainingMs = phaseMs
    }

    property int stepSerial: 0      // change à chaque nouvelle étape (animation)
    property int stepTarget: 0      // étape visée par l'animation (position dans seq)
    property bool stepNewSeq: false // l'étape visée est dans une nouvelle répétition / un nouveau bloc
    function bumpStep(target, newSeq) {
        stepTarget = target
        stepNewSeq = newSeq
        stepSerial++
    }
    function enterStep(pos, startAt) {
        seqPos = pos
        showStep(block, seq[pos])
        endTime = startAt + phaseMs
        remainingMs = phaseMs
        countLast = 0
        soonDone = false
        soonPlayed = false
        // En pause (séance préparée, étape passée), bip et annonce
        // attendent la lecture.
        if (running) {
            introPending = false
            stepIntro()
        } else {
            introPending = true
            stopVoice()
        }
    }

    property bool introPending: false
    function stepIntro() {
        const pos = seqPos
        const s = stepAt(block, seq[pos])
        if (settings.sounds) {
            if (curType === "work") workSound.play()
            else if (curType === "rest") restSound.play()
        }

        // Annonce : la répétition au début de sa première étape hors
        // préparation, puis l'étape elle-même (jamais le nom du bloc).
        const texts = []
        const firstMain = seq.findIndex(i => stepAt(block, i).type !== "prep")
        if (pos === firstMain && blockRounds(block) !== 1)
            texts.push(roundText(block, round))
        if (s.seconds > 0)
            texts.push(durationText(s.seconds))
        texts.push(stepText(s))
        announce(texts)
    }

    function finish() {
        elapsedBaseMs += phaseMs
        phase = "done"
        running = false
        remainingMs = 0
        if (settings.sounds) doneSound.play()
        announce(["Séance terminée."])
    }

    function advance(startAt) {
        if (seqPos + 1 < seq.length) {
            elapsedBaseMs += phaseMs
            bumpStep(seqPos + 1, false); enterStep(seqPos + 1, startAt)
            return
        }
        // Répétition suivante du bloc, sinon bloc suivant.
        if (!isLastRoundOf(block, round)) {
            const next = sequenceFor(block, round + 1)
            if (next.length) {
                elapsedBaseMs += phaseMs
                round += 1
                seq = next
                bumpStep(0, true); enterStep(0, startAt)
                return
            }
        }
        const b = nextPlayable(block + 1)
        if (b < 0) {
            finish()
            return
        }
        elapsedBaseMs += phaseMs
        block = b
        round = 1
        seq = sequenceFor(b, 1)
        bumpStep(0, true); enterStep(0, startAt)
    }

    // Saute au début de la répétition r du bloc b (début à startMs depuis le
    // départ de la séance). En marche, la séance continue ; en pause, avant
    // le départ ou une fois finie, elle se met en place en pause.
    function jumpTo(b, r, startMs) {
        if (phase === "done")
            reset()
        if (phase !== "run") {
            phase = "run"
            running = false
        }
        seeking = false
        block = b
        round = r
        seq = sequenceFor(b, r)
        elapsedBaseMs = startMs
        enterStep(0, Date.now())
    }

    // Saute à l'étape pos de la répétition en cours (clic sur l'anneau fin).
    // Le temps écoulé suit la position : les étapes qu'on enjambe comptent
    // (ou se décomptent) entières. En marche, la séance continue ; en pause,
    // l'étape est mise en place en pause.
    function goToStep(pos) {
        if (!prepareRun() || pos < 0 || pos >= seq.length)
            return
        seeking = false
        let delta = 0
        const lo = Math.min(pos, seqPos), hi = Math.max(pos, seqPos)
        for (let k = lo; k < hi; k++)
            delta += stepAt(block, seq[k]).seconds * 1000
        elapsedBaseMs += pos > seqPos ? delta : -delta
        if (pos !== seqPos)     // même étape : on la relance sans animer les noms
            bumpStep(pos, false)
        enterStep(pos, Date.now())
    }

    // Met la séance en place sur sa première étape, en pause. Faux s'il
    // n'y a rien à jouer.
    function prepareRun() {
        if (phase === "run")
            return true
        if (phase === "done")
            reset()
        const b = nextPlayable(0)
        if (b < 0)
            return false
        block = b
        round = 1
        seq = sequenceFor(b, 1)
        elapsedBaseMs = 0
        phase = "run"
        running = false
        enterStep(0, Date.now())
        return true
    }

    function toggle() {
        if (running) {
            remainingMs = Math.max(0, endTime - Date.now())
            running = false
            return
        }
        if (phase === "done")
            reset()
        if (!prepareRun())
            return                  // rien à jouer
        endTime = Date.now() + remainingMs
        running = true
        if (introPending) {
            introPending = false
            stepIntro()
        }
    }

    // Passe à l'étape suivante (en marche comme en pause ; avant le départ,
    // la séance est mise en place en pause). L'étape sautée compte entière
    // dans le temps écoulé, qui suit la position dans la séance.
    function skip() {
        if (phase !== "run") {
            if (!prepareRun())
                return
        }
        advance(Date.now())
    }

    // Glisser sur le grand anneau : règle l'avancement de l'étape en
    // cours (fraction de sa durée). Pendant le geste, le temps est figé ; au
    // lâcher, il repart (étape finie si on est allé jusqu'au bout).
    property bool seeking: false
    function seekTo(f) {
        if (!prepareRun())
            return
        seeking = true
        remainingMs = (1 - Math.max(0, Math.min(1, f))) * phaseMs
    }
    function endSeek() {
        if (!seeking)
            return
        seeking = false
        countLast = Math.ceil(remainingMs / 1000)   // pas de chiffre au lâcher
        // L'annonce de l'étape suivante peut être redite si on est revenu
        // avant son moment.
        soonDone = false
        soonPlayed = false
        if (remainingMs < 300) {
            advance(Date.now())
            return
        }
        endTime = Date.now() + remainingMs
    }

    function reset() {
        running = false
        phase = "idle"
        block = 0
        round = 0
        seq = []
        seqPos = 0
        elapsedBaseMs = 0
        introPending = false
        stopVoice()
        preview()
    }

    // Le temps est calculé à partir de l'heure de fin et non en comptant les
    // ticks : pas de dérive, même si la fenêtre est cachée ou ralentie.
    Timer {
        interval: 33
        repeat: true
        running: win.running && !win.seeking
        onTriggered: {
            const now = Date.now()
            // Boucle au cas où plusieurs étapes se seraient écoulées d'un coup.
            while (win.running && now >= win.endTime)
                win.advance(win.endTime)
            if (win.running) {
                win.remainingMs = win.endTime - now
                win.countdownTick()
            }
        }
    }

    // Gain appliqué aux sons : le carré du curseur, pour que sa course
    // paraisse régulière à l'oreille.
    readonly property real gain: settings.volume * settings.volume
    readonly property real voiceGain: settings.voiceVolume * settings.voiceVolume
    function levelOf(voice) { return voice ? settings.voiceVolume : settings.volume }
    function setVolume(v, voice) {
        const c = Math.max(0, Math.min(1, v))
        if (voice) settings.voiceVolume = c
        else settings.volume = c
    }
    // Molette : un cran mène au multiple de 5 suivant (47 → 50 ou 45). Le
    // pavé tactile envoie des fractions de cran, cumulées jusqu'à en faire un.
    property int wheelRest: 0
    function wheelVolume(event, voice) {
        wheelRest += event.angleDelta.y
        const n = Math.trunc(wheelRest / 120)
        if (n === 0)
            return
        wheelRest -= n * 120
        const percent = Math.round(levelOf(voice) * 100)
        const step = n > 0 ? Math.floor(percent / 5) : Math.ceil(percent / 5)
        setVolume((step + n) * 5 / 100, voice)
    }

    // Sortie audio : celle par défaut du moment. Sans cela, Qt garde celle du
    // lancement et plus rien ne s'entend si elle disparaît (casque débranché).
    MediaDevices { id: devices }
    SoundEffect { id: workSound; source: soundDir + "/work.wav"; volume: win.gain; audioDevice: devices.defaultAudioOutput }
    SoundEffect { id: restSound; source: soundDir + "/rest.wav"; volume: win.gain; audioDevice: devices.defaultAudioOutput }
    SoundEffect { id: doneSound; source: soundDir + "/done.wav"; volume: win.gain; audioDevice: devices.defaultAudioOutput }

    // ---- Annonces vocales (Piper, voir src/voice.cpp) ----------------------
    readonly property bool voiceAvailable: typeof voice !== "undefined" && voice.available

    function stepText(s) { return labelOf(s) + "." }
    // Durée annoncée avant le nom de l'étape : « 30 secondes. », « 1 minute 30. »
    function durationText(n) {
        return (n > 60 ? minutesText(n) : n + (n > 1 ? " secondes" : " seconde")) + "."
    }
    // Décompte des dix dernières secondes d'une étape
    readonly property var countWords: ["un", "deux", "trois", "quatre", "cinq",
                                       "six", "sept", "huit", "neuf", "dix"]
    // Dernière minute : les dizaines de secondes restantes
    // Au-delà d'une minute, toutes les 10 s : « 1 minute 30 », « 2 minutes »
    function minutesText(n) {
        const m = Math.floor(n / 60), sec = n % 60
        return (m > 1 ? m + " minutes" : "une minute") + (sec ? " " + sec : "")
    }
    // Annonce des n secondes restantes (n multiple de 10, au-delà de 10)
    function tensText(n) { return n > 60 ? minutesText(n) : (tensWords[n] ?? "") }
    readonly property var tensWords: ({ 20: "vingt", 30: "trente", 40: "quarante",
                                        50: "cinquante", 60: "soixante" })
    // À dix secondes : ce qui vient (« Récupération dans dix. »)
    function soonText(label) { return (label !== "" ? label : "Fin") + " dans dix." }
    function roundText(b, r) {
        const n = blockRounds(b)
        return r + " sur " + n + "."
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
            for (let b = 0; b < blockModel.count; b++) {
                const blk = blockModel.get(b)
                if (blk.prep > 0) {
                    const ps = win.stepAt(b, -1)
                    texts.push(win.stepText(ps), win.soonText(win.labelOf(ps)),
                               win.durationText(blk.prep))
                }
                for (let i = 0; i < blk.steps.count; i++)
                    if (blk.steps.get(i).seconds > 0) {
                        texts.push(win.stepText(blk.steps.get(i)),
                                   win.durationText(blk.steps.get(i).seconds))
                        texts.push(win.soonText(win.labelOf(blk.steps.get(i))))
                    }
                if (blk.rounds !== 1) {
                    for (let r = 1; r <= blk.rounds; r++)
                        texts.push(win.roundText(b, r))
                }
            }
            texts.push("Séance terminée.", win.soonText(""))
            // Annonces des dizaines au-delà d'une minute, jusqu'à la plus
            // longue étape
            let longest = 0
            for (let b = 0; b < blockModel.count; b++)
                for (let i = 0; i < win.stepsOf(b).count; i++)
                    longest = Math.max(longest, win.stepsOf(b).get(i).seconds)
            for (let b = 0; b < blockModel.count; b++)
                longest = Math.max(longest, blockModel.get(b).prep)
            const tens = Object.values(win.tensWords)
            for (let n = 70; n < longest; n += 10)
                tens.push(win.minutesText(n))
            voice.prepare(win.countWords.concat(tens, texts))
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
        countPlayer.stop()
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

    // Dans chaque étape : toutes les 10 s le temps restant (« 1 minute 30 »,
    // puis dans la dernière minute « trente »), puis à dix secondes l'étape suivante (« Récupération
    // dans dix. ») et le décompte « neuf … un ». Pas au tout début d'une
    // étape, jamais par-dessus l'annonce ni par-dessus le mot précédent.
    property int countLast: 0
    property bool soonDone: false
    property bool soonPlayed: false
    property var clipMs: ({})       // durée mesurée de chaque phrase
    property string probeText: ""
    MediaPlayer {
        id: probe
        audioOutput: AudioOutput { muted: true }
        onDurationChanged: if (duration > 0 && win.probeText !== "") {
            win.clipMs[win.probeText] = duration
        }
    }

    // « X dans dix » : lancée assez tôt pour que « dix » tombe à 10 s
    // restantes (« dix » dure environ 0,35 s).
    function soonTick() {
        if (soonDone || !voiceAvailable || !settings.voice
                || remainingMs > 25000 || phaseMs - remainingMs < 1000)
            return
        const nx = nextStep()
        const text = soonText(nx ? nx.label : "")
        const url = voice.cached(text)
        if (url.toString() === "")
            return
        const dur = clipMs[text]
        if (dur === undefined) {
            if (probeText !== text) {
                probeText = text
                probe.source = url
            }
            if (remainingMs > 14000)
                return
        }
        const startAt = 10000 - 350 + (dur === undefined ? 1500 : dur)
        if (remainingMs > startAt)
            return
        // Plus le temps de la dire (étape courte, annonce trop longue) :
        // on y renonce, le décompte « dix, neuf, huit… » prend le relais.
        if (remainingMs < startAt - 400) {
            soonDone = true
            return
        }
        if (voiceQueue.length > 0 || voiceWaiting !== ""
                || voicePlayer.playbackState === MediaPlayer.PlayingState
                || countPlayer.playbackState === MediaPlayer.PlayingState)
            return
        soonDone = true
        soonPlayed = true
        countPlayer.source = url
        countPlayer.play()
    }

    function countdownTick() {
        soonTick()
        const n = Math.ceil(remainingMs / 1000)
        if (n < 1 || n === countLast || n >= Math.ceil(phaseMs / 1000))
            return
        countLast = n
        let text = ""
        if (n === 10) {
            text = soonPlayed ? "" : countWords[9]
        } else if (n < 10) {
            text = countWords[n - 1]
        } else if (n % 10 === 0) {
            text = tensText(n)
        }
        if (text === "" || !voiceAvailable || !settings.voice || voiceQueue.length > 0 || voiceWaiting !== ""
                || voicePlayer.playbackState === MediaPlayer.PlayingState
                || countPlayer.playbackState === MediaPlayer.PlayingState)
            return
        const url = voice.cached(text)
        if (url.toString() === "")
            return              // pas encore synthétisé : on se tait
        countPlayer.source = url
        countPlayer.play()
    }

    MediaPlayer {
        id: countPlayer
        audioOutput: AudioOutput { volume: win.voiceGain; device: devices.defaultAudioOutput }
    }

    MediaPlayer {
        id: voicePlayer
        audioOutput: AudioOutput { volume: win.voiceGain; device: devices.defaultAudioOutput }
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
        const h = Math.floor(s / 3600)
        const m = Math.floor((s % 3600) / 60)
        const r = s % 60
        const ss = (r < 10 ? "0" : "") + r
        return h > 0 ? h + ":" + (m < 10 ? "0" : "") + m + ":" + ss : m + ":" + ss
    }

    function centerLabel() {
        // Avant le départ : l'étape qui démarrera (en gris).
        if (phase === "idle") return phaseMs > 0 ? curLabel : "Aucune étape"
        if (phase === "done") return "Terminé"
        return curLabel
    }

    // Étape qui suit celle affichée : { b, label } (b : son bloc), ou null en
    // fin de séance. Avant le départ, celle qui suit la première étape.
    function nextStep() {
        editsVersion
        let b = block, r = round, sq = seq, pos = seqPos
        if (phase === "done") return null
        if (phase === "idle") {
            b = nextPlayable(0)
            if (b < 0) return null
            r = 1; sq = sequenceFor(b, 1); pos = 0
        }
        if (pos + 1 < sq.length) return stepInfo(b, sq[pos + 1])
        return afterSeq(b, r)
    }
    function stepInfo(b, i) {
        return { b: b, label: labelOf(stepAt(b, i)), type: stepAt(b, i).type, seconds: stepAt(b, i).seconds }
    }
    // Étape qui suit la répétition r du bloc b (ou null à la fin de la séance).
    function afterSeq(b, r) {
        if (!isLastRoundOf(b, r)) {
            const nx = sequenceFor(b, r + 1)
            if (nx.length) return stepInfo(b, nx[0])
        }
        const nb = nextPlayable(b + 1)
        return nb < 0 ? null : stepInfo(nb, sequenceFor(nb, 1)[0])
    }
    // Pour l'affichage : à l'entrée d'un bloc, on annonce sa première vraie
    // étape plutôt que sa préparation.
    function shownStep(n) {
        if (!n || n.type !== "prep" || n.label !== "") return n
        const sq = sequenceFor(n.b, 1)
        return sq.length > 1 ? stepInfo(n.b, sq[1]) : n
    }
    // Texte d'une étape à venir : son nom seul, même si elle ouvre le bloc suivant.
    function entryText(n) { return n.label }
    // Les étapes de la répétition affichée, puis celle qui suit (ou « Fin ») :
    // la colonne qui défile autour du décompte.
    function reelEntries() {
        editsVersion
        if (phase === "done") return [{ label: "", type: "", seconds: 0 }]
        let b = block, r = round, sq = seq
        if (phase === "idle") {
            b = nextPlayable(0)
            if (b < 0) return [{ label: "", type: "", seconds: 0 }]
            r = 1; sq = sequenceFor(b, 1)
        }
        const out = sq.map(i => stepInfo(b, i))
        const n = shownStep(afterSeq(b, r))
        out.push(n ? { label: entryText(n), type: n.type, seconds: n.seconds }
                   : { label: "Fin", type: "", seconds: 0 })
        return out
    }
    function nextDuration() {
        if (phase === "done") return ""
        const n = shownStep(nextStep())
        return n && n.seconds > 0 ? fmt(n.seconds * 1000) : ""
    }
    function nextText() {
        if (phase === "done") return ""
        const n = shownStep(nextStep())
        return n ? entryText(n) : "Fin"
    }

    // Raccourcis : Espace = lecture / pause, R = remise à zéro, N ou → =
    // étape suivante (sans effet
    // pendant la saisie dans un champ ou une fenêtre d'édition).
    Shortcut { sequence: "Space"; enabled: !editor.opened && !blockEditor.opened; onActivated: win.toggle() }
    Shortcut { sequence: "R"; enabled: !editor.opened && !blockEditor.opened; onActivated: win.reset() }
    Shortcut { sequences: ["N", "Right"]; enabled: !editor.opened && !blockEditor.opened; onActivated: win.skip() }
    Shortcut { sequence: StandardKey.Quit; onActivated: Qt.quit() }

    // Un clic hors des champs leur retire le focus (Espace redevient Lecture).
    TapHandler { onTapped: win.contentItem.forceActiveFocus() }

    // ---- Interface -------------------------------------------------------
    // Fenêtre large : minuteur à gauche, blocs à droite. Fenêtre étroite :
    // l'un au-dessus de l'autre.
    readonly property bool wide: width >= 760

    GridLayout {
        anchors.fill: parent
        anchors.margins: 20
        columns: win.wide ? 2 : 1
        columnSpacing: 32
        rowSpacing: 16

        // ---- Minuteur : anneaux et commandes ------------------------------
        ColumnLayout {
            Layout.fillWidth: true
            Layout.fillHeight: win.wide
            spacing: 0

            // Anneaux et boutons forment un bloc aligné en haut, comme la
            // liste des blocs : l'espace en trop va en bas. Fenêtre large :
            // autant de marge sous les boutons qu'au-dessus du grand anneau,
            // quand la hauteur limite la taille.
            // Anneau : l'étape en cours ; sous les boutons, la barre de la
            // séance entière.
            Item {
                id: dial
                Layout.fillWidth: true
                // Fenêtre large : haut du grand anneau au niveau du haut des
                // lettres du titre de la séance (même marge au-dessus).
                Layout.topMargin: win.wide ? Math.max(0, Math.round(sessionHeader.y + sessionTitleCol.y + sessionTitle.y
                    + sessionTitle.baselineOffset + titleMetrics.tightBoundingRect("S").y)) : 0
                Layout.bottomMargin: Layout.topMargin
                Layout.alignment: Qt.AlignTop
                FontMetrics { id: titleMetrics; font: sessionTitle.font }
                Layout.fillHeight: true
                Layout.minimumHeight: 180
                Layout.maximumHeight: geom(fitSize(width, 1e6)).bottom
                // Fenêtre large : il prend toute la hauteur qu'il peut
                // utiliser (l'espaceur dessous prend le reste). Fenêtre
                // étroite : au plus 55 % de la hauteur, la liste des blocs
                // suit juste dessous.
                Layout.preferredHeight: win.wide ? Layout.maximumHeight
                                                 : geom(fitSize(width, win.height * 0.55)).bottom

                // Grand anneau en haut ; dessous, la rangée de boutons
                // (80 px), puis la barre de la séance (une pastille par
                // répétition) avec le temps restant à son extrémité.
                // Pour un grand anneau de diamètre s (origine : haut du grand
                // anneau, centre horizontal du grand anneau).
                // Échelle des boutons : taille normale tant que le grand
                // anneau fait au moins 280 px, réduite avec lui en dessous
                // (au plus de moitié environ).
                function buttonScale(s) { return Math.min(1, Math.max(0.55, s / 280)) }
                function geom(s) {
                    const b = buttonScale(s)
                    const top = s + 14 * b               // haut des boutons
                    const barTop = top + 80 * b + 18 * b // haut de la barre
                    const bottom = barTop + 22 * b
                    return { top: top, barTop: barTop, bottom: bottom, b: b }
                }
                // Plus grand diamètre qui tient dans w × h.
                // (Recherche par dichotomie : l'ensemble grandit avec le
                // diamètre, et ainsi il touche exactement le bord limitant.)
                function fitSize(w, h) {
                    const fits = (sz) => geom(sz).bottom <= h + 0.5
                    let lo = 0, hi = Math.max(0, Math.min(w, h))
                    if (fits(hi)) return hi
                    for (let i = 0; i < 30; i++) {
                        const mid = (lo + hi) / 2
                        if (fits(mid)) lo = mid
                        else hi = mid
                    }
                    return lo
                }

                readonly property real size: fitSize(width, height)
                readonly property var g: geom(size)
                readonly property real cx: width / 2
                readonly property real cy: size / 2
                readonly property real buttonsTop: g.top
                readonly property real stroke: Math.max(10, size * 0.07)
                readonly property real radius: (size - stroke) / 2

                Shape {
                    id: mainRing
                    x: dial.cx - dial.size / 2
                    y: dial.cy - dial.size / 2
                    width: dial.size
                    height: dial.size
                    preferredRendererType: Shape.CurveRenderer

                    // Survol de la couronne : aperçu du réglage. L'arc plein
                    // s'arrête au plus court des deux (actuel, sous le
                    // curseur) ; l'écart entre les deux, qui changerait de
                    // teinte, est en teinte intermédiaire.
                    readonly property bool preview: seekArea.enabled && seekArea.onRing && !seekArea.pressed
                    // Départ de la couronne : début de l'étape en cours sur
                    // l'anneau fin (fraction de tour depuis 12 h, sens horaire).
                    // Il glisse en douceur d'une étape à l'autre.
                    property real off: 0
                    property real offTarget: 0   // cible cumulée : on tourne toujours dans le même sens
                    Behavior on off { NumberAnimation { duration: 350; easing.type: Easing.InOutCubic } }
                    // Même écart que sur l'anneau fin entre la fin et le début de l'étape
                    readonly property real span: 360 - stepRing.gap
                    // Bouts arrondis : le rond dépasse de la moitié de l'épaisseur,
                    // donc l'arc est raccourci de cet angle à chaque bout pour que
                    // l'étendue visible reste celle de l'étape.
                    readonly property real cap: (dial.stroke / 2) / dial.radius * 180 / Math.PI
                    readonly property real lo: preview ? Math.min(win.fraction, seekArea.hoverF) : win.fraction
                    readonly property real hi: preview ? Math.max(win.fraction, seekArea.hoverF) : win.fraction

                    ShapePath {
                        strokeColor: Qt.alpha(win.phaseColor, 0.22)   // temps restant : teinte pâle de la phase, comme l'anneau fin
                        strokeWidth: dial.stroke
                        fillColor: "transparent"
                        capStyle: ShapePath.RoundCap
                        PathAngleArc {
                            centerX: dial.size / 2; centerY: dial.size / 2
                            radiusX: dial.radius; radiusY: dial.radius
                            startAngle: -90 + 360 * mainRing.off + mainRing.cap
                            sweepAngle: mainRing.span - 2 * mainRing.cap
                        }
                    }
                }

                // Remplissage de la couronne : bord avant droit, rogné par les
                // bouts arrondis de la piste (masque), comme les pastilles de la barre.
                Item {
                    x: mainRing.x; y: mainRing.y
                    width: dial.size; height: dial.size
                    layer.enabled: true
                    layer.effect: MultiEffect {
                        maskEnabled: true
                        maskSource: mainFillMask
                    }
                    Shape {
                        anchors.fill: parent
                        preferredRendererType: Shape.CurveRenderer
                        ShapePath {
                            strokeColor: !mainRing.preview ? "transparent"
                                       : win.mix(win.phaseColor, theme.bg, 0.5)   // zone qui changerait (ajoutée ou retirée) : teinte intermédiaire
                            strokeWidth: dial.stroke
                            fillColor: "transparent"
                            capStyle: ShapePath.FlatCap
                            PathAngleArc {
                                centerX: dial.size / 2; centerY: dial.size / 2
                                radiusX: dial.radius; radiusY: dial.radius
                                // non bridé : le masque arrondit les bouts
                                startAngle: -90 + 360 * mainRing.off + mainRing.span * mainRing.lo
                                sweepAngle: mainRing.span * (mainRing.hi - mainRing.lo)
                            }
                        }
                        ShapePath {
                            strokeColor: win.phaseColor
                            strokeWidth: dial.stroke
                            fillColor: "transparent"
                            capStyle: ShapePath.FlatCap
                            PathAngleArc {
                                centerX: dial.size / 2; centerY: dial.size / 2
                                radiusX: dial.radius; radiusY: dial.radius
                                startAngle: -90 + 360 * mainRing.off
                                sweepAngle: mainRing.span * mainRing.lo   // l'arc se remplit dans le sens horaire
                            }
                        }
                    }
                }
                Item {
                    id: mainFillMask
                    x: mainRing.x; y: mainRing.y
                    width: dial.size; height: dial.size
                    visible: false
                    layer.enabled: true
                    Shape {
                        anchors.fill: parent
                        preferredRendererType: Shape.CurveRenderer
                        ShapePath {
                            strokeColor: "black"
                            strokeWidth: dial.stroke
                            fillColor: "transparent"
                            capStyle: ShapePath.RoundCap
                            PathAngleArc {
                                centerX: dial.size / 2; centerY: dial.size / 2
                                radiusX: dial.radius; radiusY: dial.radius
                                startAngle: -90 + 360 * mainRing.off + mainRing.cap
                                sweepAngle: mainRing.span - 2 * mainRing.cap
                            }
                        }
                    }
                }

                // Anneau fin à l'intérieur de la couronne : les étapes de la
                // répétition en cours, une couleur par phase, longueur
                // proportionnelle à la durée. Passées pleines, en cours
                // remplie par la progression, à venir pâles. Caché s'il n'y a qu'une étape.
                Item {
                    id: stepRing
                    x: mainRing.x; y: mainRing.y
                    width: dial.size; height: dial.size
                    readonly property real w: Math.max(4, dial.stroke * 0.3)
                    readonly property real r: dial.radius - dial.stroke / 2 - w / 2 - 3   // 3 px d'écart avec la couronne
                    readonly property var segs: {
                        win.editsVersion
                        let b = win.block, r = win.round
                        if (win.phase === "done") return []
                        if (win.phase === "idle") { b = win.nextPlayable(0); r = 1 }
                        if (b < 0 || b >= blockModel.count) return []
                        const idx = win.sequenceFor(b, r)
                        if (idx.length < 2) return []
                        let total = 0
                        for (const i of idx) total += win.stepAt(b, i).seconds
                        const gap = stepRing.gap
                        let a = -90   // l'espace est en fin d'étape : le début reste aligné sur la couronne
                        const out = []
                        for (let k = 0; k < idx.length; k++) {
                            const st = win.stepAt(b, idx[k])
                            const sw = 360 * st.seconds / total
                            out.push({ type: st.type, start: a, sweep: Math.max(1, sw - gap), pos: k })
                            a += sw
                        }
                        return out
                    }
                    visible: segs.length > 0
                    readonly property real gap: 2    // degrés entre deux étapes
                    property int hoverPos: -1        // étape sous le curseur (-1 : aucune)
                    // Limite entre la zone de la couronne et celle de l'anneau fin
                    readonly property real bound: dial.radius - dial.stroke / 2 - 1.5
                    // Bouts arrondis : arcs raccourcis de l'angle du rond (voir mainRing)
                    readonly property real cap: (w / 2) / r * 180 / Math.PI
                    // Début de l'étape en cours, en fraction de tour depuis 12 h
                    readonly property real curStart: {
                        for (const g of segs)
                            if (g.pos === win.seqPos) return (g.start + 90) / 360
                        return 0
                    }
                    onCurStartChanged: {
                        const m = (((curStart - mainRing.offTarget) % 1) + 1) % 1
                        if (m > 0) { mainRing.offTarget += m; mainRing.off = mainRing.offTarget }
                    }
                    // Cliquer sur une étape : y aller. Zone plus épaisse que le
                    // trait ; au survol, l'étape visée s'éclaircit.
                    MouseArea {
                        id: stepArea
                        anchors.fill: parent
                        hoverEnabled: true
                        function posAt(mx, my) {
                            const dx = mx - width / 2, dy = my - height / 2
                            const d = Math.sqrt(dx * dx + dy * dy)
                            if (d >= stepRing.bound || d < stepRing.r - stepRing.w * 1.5)
                                return -1
                            let a = Math.atan2(dx, -dy) * 180 / Math.PI - 90
                            while (a < -90) a += 360
                            while (a >= 270) a -= 360
                            for (const g of stepRing.segs)
                                if (a >= g.start && a < g.start + g.sweep + stepRing.gap)
                                    return g.pos
                            return -1
                        }
                        cursorShape: stepRing.hoverPos >= 0 ? Qt.PointingHandCursor : Qt.ArrowCursor
                        onPositionChanged: (mouse) => stepRing.hoverPos = posAt(mouse.x, mouse.y)
                        onExited: stepRing.hoverPos = -1
                        // Au relâché, sur l'étape pressée seulement
                        property int pressedPos: -1
                        onPressed: (mouse) => {
                            pressedPos = posAt(mouse.x, mouse.y)
                            if (pressedPos < 0)
                                mouse.accepted = false
                        }
                        onReleased: (mouse) => {
                            if (posAt(mouse.x, mouse.y) === pressedPos)
                                win.goToStep(pressedPos)
                        }
                    }
                    Repeater {
                        model: stepRing.segs
                        delegate: Shape {
                            required property var modelData
                            anchors.fill: parent
                            preferredRendererType: Shape.CurveRenderer
                            // Passée : pleine (temps écoulé, aussi quand l'étape
                            // est sautée) ; en cours : fond pâle que la
                            // progression remplit ; à venir : pâle.
                            readonly property bool past: win.phase === "run" && modelData.pos < win.seqPos
                            readonly property bool current: modelData.pos === win.seqPos
                            // Survolée : la teinte change, pour montrer qu'on peut y cliquer.
                            readonly property bool hovered: stepRing.hoverPos === modelData.pos
                            ShapePath {
                                strokeColor: Qt.alpha(win.colorOf(modelData.type), past ? (hovered ? 0.7 : 1) : (hovered ? 0.55 : 0.22))
                                strokeWidth: stepRing.w
                                fillColor: "transparent"
                                capStyle: ShapePath.RoundCap
                                PathAngleArc {
                                    centerX: dial.size / 2; centerY: dial.size / 2
                                    radiusX: stepRing.r; radiusY: stepRing.r
                                    startAngle: modelData.start + stepRing.cap
                                    sweepAngle: Math.max(0.1, modelData.sweep - 2 * stepRing.cap)
                                }
                            }
                            // Remplissage : bord avant droit, rogné par les bouts
                            // arrondis de l'étape (masque, voir la couronne)
                            Item {
                                anchors.fill: parent
                                visible: current && mainRing.hi > 0
                                layer.enabled: visible
                                layer.effect: MultiEffect {
                                    maskEnabled: true
                                    maskSource: stepMask
                                }
                                Shape {
                                    anchors.fill: parent
                                    preferredRendererType: Shape.CurveRenderer
                                    // Survol de la couronne : le même aperçu,
                                    // reporté sur l'étape en cours (voir mainRing)
                                    ShapePath {
                                        strokeColor: !mainRing.preview ? "transparent"
                                                   : win.mix(win.colorOf(modelData.type), theme.bg, 0.5)
                                        strokeWidth: stepRing.w
                                        fillColor: "transparent"
                                        capStyle: ShapePath.FlatCap
                                        PathAngleArc {
                                            centerX: dial.size / 2; centerY: dial.size / 2
                                            radiusX: stepRing.r; radiusY: stepRing.r
                                            startAngle: modelData.start + modelData.sweep * mainRing.lo
                                            sweepAngle: modelData.sweep * (mainRing.hi - mainRing.lo)
                                        }
                                    }
                                    ShapePath {
                                        strokeColor: win.colorOf(modelData.type)
                                        strokeWidth: stepRing.w
                                        fillColor: "transparent"
                                        capStyle: ShapePath.FlatCap
                                        PathAngleArc {
                                            centerX: dial.size / 2; centerY: dial.size / 2
                                            radiusX: stepRing.r; radiusY: stepRing.r
                                            startAngle: modelData.start
                                            sweepAngle: modelData.sweep * mainRing.lo
                                        }
                                    }
                                }
                            }
                            Item {
                                id: stepMask
                                anchors.fill: parent
                                visible: false
                                layer.enabled: current
                                Shape {
                                    anchors.fill: parent
                                    preferredRendererType: Shape.CurveRenderer
                                    ShapePath {
                                        strokeColor: "black"
                                        strokeWidth: stepRing.w
                                        fillColor: "transparent"
                                        capStyle: ShapePath.RoundCap
                                        PathAngleArc {
                                            centerX: dial.size / 2; centerY: dial.size / 2
                                            radiusX: stepRing.r; radiusY: stepRing.r
                                            startAngle: modelData.start + stepRing.cap
                                            sweepAngle: Math.max(0.1, modelData.sweep - 2 * stepRing.cap)
                                        }
                                    }
                                }
                            }
                        }
                    }
                }

                // Le décompte est centré dans l'anneau, le nom de l'étape en cours
                // au-dessus. Toutes les étapes de la répétition (puis la suivante,
                // ou « Fin ») sont disposées en colonne, comme sur un tambour : à
                // chaque changement d'étape, la colonne défile jusqu'à l'étape
                // visée, qu'elle soit voisine ou loin devant ou derrière. Chaque
                // ligne se place d'après son écart rel à l'étape affichée : 0 en
                // grand au centre, 1 en petit, en gris, à la place de la suivante,
                // négatif au-dessus (elle s'efface), au-delà de 1 elle sort par le bas.
                property bool ghostOn: false     // ligne de l'ancienne étape, devant la nouvelle répétition
                readonly property int base: ghostOn ? 1 : 0
                readonly property int curPos: win.phase === "run" ? win.seqPos : 0
                // Défilement : animProg va de 0 à 1 ; la position suit à
                // travers un profil à crans (voir detent) qui ralentit à chaque
                // étape rencontrée, quand elle passe par son plus gros affichage.
                property real animProg: 0
                property int animFrom: 0
                property int animDist: 1
                property int animSign: 1
                readonly property real animPos: animFrom + animSign * detent(animDist * animProg)
                function detent(u) { return u - 0.5 * Math.sin(2 * Math.PI * u) / (2 * Math.PI) }
                // Le décompte est grisé en pause, d'autant plus que la ligne est
                // près du centre (une ligne qui devient l'étape en cours ne clignote pas).
                property real pauseDim: !win.running && win.phase === "run" ? 0.5 : 0
                Behavior on pauseDim { NumberAnimation { duration: 150 } }
                // Ligne dont le texte est figé au départ de l'animation (l'étape
                // quittée garde son dernier temps affiché).
                property int snapIdx: -1
                property string snapName: ""
                property string snapTime: ""
                property color snapNameColor: theme.text
                readonly property real reelPos: reelAnim.running ? animPos : base + curPos
                readonly property var reel: {
                    const e = win.reelEntries()
                    return ghostOn ? [{ label: "", type: "", seconds: 0 }].concat(e) : e
                }
                function yOf(r, dy) { return r <= 1 ? r * dy : dy + (r - 1) * dy * 0.7 }
                function scaleOf(r, sc) {
                    return r < 0 ? 1 - r * (sc - 1) : r <= 1 ? 1 + r * (sc - 1) : sc * (1 - 0.3 * (r - 1))
                }
                function opacityOf(r) {
                    return r < 0 ? Math.max(0, 1 + 1.6 * r) : r <= 1 ? 1 : Math.max(0, 2 - r)
                }
                // Mesures : la place et la taille de l'étape suivante, relevées sur
                // une mise en page témoin invisible.
                readonly property real cdDy: nextCol.y + nextDur.y + nextDur.height / 2
                                             - (probeCd.y + probeCd.height / 2)
                readonly property real cdScale: nextDur.font.pixelSize / probeCd.font.pixelSize
                readonly property real nmDy: nextCol.y + nextLine.y + nextLine.height / 2
                                             - (probeName.y + probeName.height / 2)
                readonly property real nmScale: nextLine.font.pixelSize / probeName.font.pixelSize
                readonly property color greyed: win.mix(theme.text, theme.bg, 0.5)
                Connections {
                    target: win
                    function onStepSerialChanged() {
                        // Appelé avant le changement d'étape : ce qui est affiché est
                        // encore l'ancienne étape.
                        reelAnim.stop()
                        const ghost = win.stepNewSeq
                        dial.snapName = win.centerLabel()
                        dial.snapTime = win.fmt(win.remainingMs)
                        dial.snapNameColor = win.phaseColor
                        dial.ghostOn = ghost
                        const from = ghost ? 0 : dial.curPos
                        const to = ghost ? 1 : win.stepTarget
                        dial.snapIdx = from
                        dial.animFrom = from
                        dial.animDist = Math.abs(to - from)
                        dial.animSign = to > from ? 1 : -1
                        dial.animProg = 0
                        reelAnim.duration = Math.min(1100, 550 + 150 * (dial.animDist - 1))
                        reelAnim.start()
                    }
                }
                NumberAnimation {
                    id: reelAnim
                    target: dial
                    property: "animProg"
                    from: 0
                    to: 1
                    easing.type: Easing.InOutSine
                    onFinished: dial.ghostOn = false
                }
                // Les textes sont rognés au disque intérieur : l'étape qui arrive
                // ou s'en va est masquée sous les couronnes.
                Item {
                    id: textClip
                    x: mainRing.x; y: mainRing.y
                    width: dial.size; height: dial.size
                    layer.enabled: true
                    layer.effect: MultiEffect {
                        maskEnabled: true
                        maskSource: clipDisc
                    }
                    Repeater {
                        model: dial.reel
                        delegate: Item {
                            id: row
                            required property var modelData
                            required property int index
                            readonly property real rel: index - dial.reelPos
                            readonly property bool isCur: index - dial.base === dial.curPos
                            readonly property bool snap: index === dial.snapIdx && reelAnim.running
                            readonly property real t: Math.max(0, Math.min(1, rel))
                            anchors.fill: parent
                            visible: rel > -1.05 && rel < 2.05
                            opacity: dial.opacityOf(rel)

                            Label {
                                id: rowTime
                                anchors.centerIn: parent
                                text: row.snap ? dial.snapTime
                                    : row.isCur ? win.fmt(win.remainingMs)
                                    : row.modelData.seconds > 0 ? win.fmt(row.modelData.seconds * 1000) : ""
                                color: win.mix(theme.text, dial.greyed, row.t)
                                transform: Translate { y: dial.yOf(row.rel, dial.cdDy) }
                                scale: dial.scaleOf(row.rel, dial.cdScale)
                                font.pixelSize: probeCd.font.pixelSize
                                font.weight: Font.Light
                                font.features: { "tnum": 1 }
                                opacity: 1 - dial.pauseDim * (1 - Math.min(1, Math.abs(row.rel)))
                            }
                            Label {
                                anchors.horizontalCenter: rowTime.horizontalCenter
                                anchors.bottom: rowTime.top
                                anchors.bottomMargin: 4
                                width: Math.min(implicitWidth, dial.size * 0.75 / Math.min(1, dial.scaleOf(row.rel, dial.nmScale)))
                                horizontalAlignment: Text.AlignHCenter
                                elide: Text.ElideRight
                                text: row.snap ? dial.snapName
                                    : row.isCur ? win.centerLabel() : row.modelData.label
                                color: win.mix(row.snap ? dial.snapNameColor
                                               : row.isCur ? win.phaseColor
                                               : row.modelData.type !== "" ? win.colorOf(row.modelData.type) : dial.greyed,
                                               dial.greyed, row.t)
                                transform: Translate { y: dial.yOf(row.rel, dial.nmDy) }
                                scale: dial.scaleOf(row.rel, dial.nmScale)
                                font.pixelSize: probeName.font.pixelSize
                                font.weight: Font.DemiBold
                            }
                        }
                    }
                    // Mise en page témoin (invisible) : donne la place et la taille
                    // du décompte, du nom et de l'étape suivante au repos.
                    Label {
                        id: probeCd
                        anchors.centerIn: parent
                        opacity: 0
                        text: "0:00"
                        font.pixelSize: Math.max(32, dial.size * 0.22)
                        font.weight: Font.Light
                        font.features: { "tnum": 1 }
                    }
                    Label {
                        id: probeName
                        anchors.horizontalCenter: probeCd.horizontalCenter
                        anchors.bottom: probeCd.top
                        anchors.bottomMargin: 4
                        opacity: 0
                        text: "Étape"
                        font.pixelSize: Math.max(14, dial.size * 0.07)
                        font.weight: Font.DemiBold
                    }
                    ColumnLayout {
                        id: nextCol
                        anchors.horizontalCenter: probeCd.horizontalCenter
                        anchors.top: probeCd.bottom
                        anchors.topMargin: dial.size * 0.02
                        width: dial.size * 0.75
                        spacing: dial.size * 0.014   // proportionnel, comme l'écart nom / décompte
                        opacity: 0
                        Label {
                            id: nextLine
                            Layout.alignment: Qt.AlignHCenter
                            text: "Étape"
                            font.pixelSize: Math.max(11, dial.size * 0.04)
                            font.weight: Font.DemiBold
                        }
                        Label {
                            id: nextDur
                            Layout.alignment: Qt.AlignHCenter
                            text: "0:00"
                            font.pixelSize: Math.max(13, dial.size * 0.065)
                            font.weight: Font.Light
                            font.features: { "tnum": 1 }
                        }
                    }
                }
                Item {
                    id: clipDisc
                    x: mainRing.x; y: mainRing.y
                    width: dial.size; height: dial.size
                    visible: false
                    layer.enabled: true
                    Rectangle {
                        readonly property real rad: stepRing.r - stepRing.w / 2
                        anchors.centerIn: parent
                        width: 2 * rad; height: 2 * rad; radius: rad
                        color: "black"
                    }
                }


                // Cliquer ou glisser sur l'anneau : régler le temps restant
                // (l'arc et le grand chiffre suivent le geste). Seule la
                // couronne réagit ; au survol, l'arc montre le réglage à venir
                // (voir mainRing).
                MouseArea {
                    id: seekArea
                    anchors.fill: mainRing
                    enabled: win.totalMs > 0
                    hoverEnabled: true
                    preventStealing: true
                    property bool onRing: false
                    property real lastF: 0
                    property real hoverF: 0     // position du curseur sur l'anneau
                    cursorShape: onRing || pressed || stepRing.hoverPos >= 0 ? Qt.PointingHandCursor : Qt.ArrowCursor
                    function polar(mx, my) {
                        const dx = mx - width / 2, dy = my - height / 2
                        let a = Math.atan2(dx, -dy) / (2 * Math.PI)   // 0 en haut, sens horaire
                        a -= mainRing.off   // 0 au début de l'étape en cours
                        a -= Math.floor(a)
                        a = Math.min(1, a * 360 / mainRing.span)   // l'écart de fin compte pour 100 %
                        // f : avancement (0 au départ de la couronne, il monte dans le sens horaire)
                        return { d: Math.sqrt(dx * dx + dy * dy), f: a }
                    }
                    function hit(mx, my) {
                        const d = polar(mx, my).d
                        if (stepRing.visible && d < stepRing.bound)
                            return false    // zone de l'anneau fin
                        return Math.abs(d - dial.radius) <= dial.stroke * 1.2
                    }
                    onPositionChanged: (mouse) => {
                        onRing = hit(mouse.x, mouse.y)
                        // Cette zone est au-dessus de l'anneau fin : elle relaie
                        // le survol (sinon il ne lui parvient pas toujours).
                        stepRing.hoverPos = pressed ? -1 : stepArea.posAt(mouse.x, mouse.y)
                        if (!pressed) {
                            hoverF = polar(mouse.x, mouse.y).f
                            return
                        }
                        let f = polar(mouse.x, mouse.y).f
                        // Pas de saut d'un bout à l'autre en passant par le haut
                        if (Math.abs(f - lastF) > 0.5)
                            f = lastF > 0.5 ? 1 : 0
                        lastF = f
                        win.seekTo(f)
                    }
                    onPressed: (mouse) => {
                        if (!hit(mouse.x, mouse.y)) {
                            mouse.accepted = false
                            return
                        }
                        lastF = polar(mouse.x, mouse.y).f
                        win.seekTo(lastF)
                    }
                    onReleased: win.endSeek()
                    onCanceled: win.endSeek()
                    onExited: { onRing = false; stepRing.hoverPos = -1 }
                }
                // Bips, voix et paramètres : pictos en haut, alignés à droite
                // sur la barre
                Row {
                    // Fenêtre large : alignés sur la barre ; étroite : sur le
                    // bord droit (sinon ils chevauchent le grand anneau)
                    x: win.wide ? totalBar.x + totalBar.width - width : dial.width - width
                    // Fenêtre large : sur la ligne du titre de la séance
                    y: win.wide ? sessionHeader.y + (36 - height) / 2 - dial.Layout.topMargin : 0
                    spacing: 6
                    z: 2

                    IconToggle {
                        id: speaker
                        on: settings.sounds
                        onFlipped: settings.sounds = !settings.sounds
                        // Survol : curseur du volume ; molette : réglage direct
                        onHoveredChanged: if (hovered) volumePopup.open()
                        WheelHandler {
                            acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
                            onWheel: event => {
                                win.wheelVolume(event, false)
                                volumePopup.open()
                            }
                        }
                        VolumePopup {
                            id: volumePopup
                            anchorHovered: speaker.hovered
                            x: (speaker.width - width) / 2
                            y: speaker.height + 4
                        }
                        // Haut-parleur, avec ondes (selon le volume) ou croix (coupé)
                        Shape {
                            anchors.fill: parent
                            preferredRendererType: Shape.CurveRenderer
                            ShapePath {
                                strokeColor: "transparent"
                                fillColor: settings.sounds ? theme.text : theme.muted
                                startX: 9; startY: 15
                                PathLine { x: 13; y: 15 }
                                PathLine { x: 18; y: 10.5 }
                                PathLine { x: 18; y: 25.5 }
                                PathLine { x: 13; y: 21 }
                                PathLine { x: 9; y: 21 }
                                PathLine { x: 9; y: 15 }
                            }
                            ShapePath {
                                strokeColor: settings.sounds && settings.volume > 0 ? theme.text : "transparent"
                                strokeWidth: 1.8; fillColor: "transparent"; capStyle: ShapePath.RoundCap
                                PathAngleArc { centerX: 18; centerY: 18; radiusX: 4.5; radiusY: 4.5; startAngle: -45; sweepAngle: 90 }
                            }
                            ShapePath {
                                strokeColor: settings.sounds && settings.volume >= 0.5 ? theme.text : "transparent"
                                strokeWidth: 1.8; fillColor: "transparent"; capStyle: ShapePath.RoundCap
                                PathAngleArc { centerX: 18; centerY: 18; radiusX: 8.5; radiusY: 8.5; startAngle: -45; sweepAngle: 90 }
                            }
                            ShapePath {
                                strokeColor: settings.sounds ? "transparent" : theme.muted
                                strokeWidth: 1.8; fillColor: "transparent"; capStyle: ShapePath.RoundCap
                                startX: 22; startY: 14.5
                                PathLine { x: 28; y: 21.5 }
                                PathMove { x: 28; y: 14.5 }
                                PathLine { x: 22; y: 21.5 }
                            }
                        }
                    }

                    IconToggle {
                        visible: win.voiceAvailable
                        on: settings.voice
                        id: voiceToggle
                        tip: on ? "Couper l'annonce vocale" : "Activer l'annonce vocale"
                        // Survol : curseur du volume de la voix ; molette : réglage direct
                        onHoveredChanged: if (hovered) voicePopup.open()
                        WheelHandler {
                            acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
                            onWheel: event => {
                                win.wheelVolume(event, true)
                                voicePopup.open()
                            }
                        }
                        VolumePopup {
                            id: voicePopup
                            voice: true
                            anchorHovered: voiceToggle.hovered
                            x: (voiceToggle.width - width) / 2
                            y: voiceToggle.height + 4
                        }
                        onFlipped: {
                            settings.voice = !settings.voice
                            if (!settings.voice) win.stopVoice()
                            voicePrepare.restart()
                        }
                        // Barres d'égaliseur, barrées quand la voix est coupée
                        Shape {
                            anchors.fill: parent
                            preferredRendererType: Shape.CurveRenderer
                            id: bubble
                            readonly property color c: settings.voice ? theme.text : theme.muted
                            ShapePath {
                                strokeColor: bubble.c
                                strokeWidth: 1.8; fillColor: "transparent"; capStyle: ShapePath.RoundCap
                                // cinq barres d'égaliseur
                                startX: 12; startY: 16
                                PathLine { x: 12; y: 20 }
                                PathMove { x: 15; y: 14 }
                                PathLine { x: 15; y: 22 }
                                PathMove { x: 18; y: 12 }
                                PathLine { x: 18; y: 24 }
                                PathMove { x: 21; y: 14.5 }
                                PathLine { x: 21; y: 21.5 }
                                PathMove { x: 24; y: 16.5 }
                                PathLine { x: 24; y: 19.5 }
                            }
                            ShapePath {
                                strokeColor: settings.voice ? "transparent" : theme.muted
                                strokeWidth: 1.8; fillColor: "transparent"; capStyle: ShapePath.RoundCap
                                startX: 8; startY: 8
                                PathLine { x: 28; y: 28 }
                            }
                        }
                    }

                    IconToggle {
                        tip: "Couleurs"
                        onFlipped: settingsDialog.open()
                        // Engrenage : anneau et huit dents
                        Shape {
                            anchors.fill: parent
                            preferredRendererType: Shape.CurveRenderer
                            ShapePath {
                                strokeColor: theme.text
                                strokeWidth: 1.8; fillColor: "transparent"
                                startX: 23.5; startY: 18
                                PathArc { x: 12.5; y: 18; radiusX: 5.5; radiusY: 5.5 }
                                PathArc { x: 23.5; y: 18; radiusX: 5.5; radiusY: 5.5 }
                            }
                            ShapePath {
                                strokeColor: theme.text
                                strokeWidth: 3.2; fillColor: "transparent"; capStyle: ShapePath.RoundCap
                                PathSvg {
                                    path: {
                                        let d = ""
                                        for (let k = 0; k < 8; k++) {
                                            const a = k * Math.PI / 4
                                            d += "M " + (18 + 7.5 * Math.cos(a)) + " " + (18 + 7.5 * Math.sin(a))
                                               + " L " + (18 + 9.5 * Math.cos(a)) + " " + (18 + 9.5 * Math.sin(a)) + " "
                                        }
                                        return d
                                    }
                                }
                            }
                        }
                    }
                }

                // Séance : une pastille par répétition, bout à bout d'un bloc
                // au suivant, de largeur proportionnelle à sa durée ; le temps
                // restant est au bout. Pastilles passées pleines, la courante
                // se remplit, les suivantes restent vides.
                Item {
                    id: totalBar
                    readonly property real barW: dial.size   // comme le grand anneau
                    x: dial.cx - barW / 2
                    y: dial.g.barTop
                    width: barW
                    height: 22 * dial.g.b

                    readonly property real remainingMs: Math.max(0, win.totalMs - win.elapsedMs)
                    // Survol de la grande couronne : temps écoulé qu'on aurait
                    // en cliquant (-1 : pas d'aperçu).
                    readonly property real previewMs: !mainRing.preview || win.phase === "done" ? -1
                        : (win.phase === "run" ? win.elapsedBaseMs : 0) + seekArea.hoverF * win.phaseMs
                    // Pastille survolée (-1 : aucune) : aperçu du saut.
                    property int hoverIdx: -1
                    readonly property real pillGap: 2 * dial.g.b
                    readonly property real pillH: 12 * dial.g.b
                    // Les pastilles d'un bloc sont soudées (coins presque
                    // droits, seuls les bouts du bloc sont ronds), avec un
                    // écart en plus entre deux blocs.
                    readonly property real blockGap: 6 * dial.g.b
                    // Durée de chaque répétition jouée, dans l'ordre (et son
                    // début, en ms depuis le départ). La préparation d'un bloc n'a pas
                    // de pastille : sa place reste vide.
                    readonly property var pills: {
                        win.editsVersion
                        const list = []
                        let at = 0
                        let g = -1          // rang du bloc parmi ceux joués
                        for (let b = 0; b < blockModel.count; b++) {
                            if (!win.blockPlayable(b))
                                continue
                            g++
                            for (let r = 1; r <= win.blockRounds(b); r++) {
                                const from = at   // là où le clic emmène
                                let ms = 0
                                for (const i of win.sequenceFor(b, r)) {
                                    if (i < 0)
                                        at += win.stepAt(b, i).seconds * 1000
                                    else
                                        ms += win.stepAt(b, i).seconds * 1000
                                }
                                if (ms <= 0)
                                    continue
                                list.push({ start: at, from: from, ms: ms, b: b, r: r, g: g })
                                at += ms
                            }
                        }
                        return list
                    }
                    // Place pour les pastilles : la barre moins le temps (de
                    // largeur fixe, celle du temps total) et les écarts.
                    readonly property real pillsW: Math.max(0, width - timeLabel.width - 10 * dial.g.b
                                                            - Math.max(0, pills.length - 1) * pillGap
                                                            - (pills.length ? pills[pills.length - 1].g * blockGap : 0))

                    Item {
                        id: pillRow
                        height: totalBar.pillH
                        anchors.verticalCenter: parent.verticalCenter
                        Repeater {
                            model: totalBar.pills
                            Rectangle {
                                id: pill
                                required property var modelData
                                required property int index
                                x: totalBar.pillsW * modelData.start / win.totalMs
                                   + index * totalBar.pillGap + modelData.g * totalBar.blockGap
                                width: Math.max(2, totalBar.pillsW * modelData.ms / win.totalMs)
                                height: totalBar.pillH
                                readonly property bool firstOfBlock: totalBar.pills[index - 1]?.g !== modelData.g
                                readonly property bool lastOfBlock: totalBar.pills[index + 1]?.g !== modelData.g
                                readonly property real leftR: firstOfBlock ? height / 2 : 1.5
                                readonly property real rightR: lastOfBlock ? height / 2 : 1.5
                                topLeftRadius: leftR; bottomLeftRadius: leftR
                                topRightRadius: rightR; bottomRightRadius: rightR
                                // (un peu plus marqué que la piste des anneaux : sur
                                // un fond d'image, les pastilles à venir se voient)
                                // La pastille en cours est plus marquée (gris foncé), préparation du
                                // bloc comprise (de `from` au début) ;
                                // les autres, passées ou à venir, restent claires.
                                readonly property bool current: win.phase === "run"
                                    && win.elapsedMs >= modelData.from && win.elapsedMs < modelData.start + modelData.ms
                                color: current ? win.mix(theme.track, theme.muted, hovered ? 1 : 0.9)
                                               : win.mix(theme.track, theme.muted, hovered ? 0.6 : 0.3)
                                // Survol : la pastille se marque, pour montrer qu'on peut cliquer
                                readonly property bool hovered: totalBar.hoverIdx === index
                                Behavior on color { ColorAnimation { duration: 120 } }
                                readonly property real done: Math.max(0, Math.min(1, (win.elapsedMs - modelData.start) / modelData.ms))
                                // Remplissage : bord droit droit, rogné aux
                                // bouts arrondis de la pastille (masque)
                                // Aperçu (voir mainRing), sur la pastille en cours
                                // (à l'arrêt : la première) : plein jusqu'au plus
                                // court des deux, teinte intermédiaire entre eux.
                                readonly property bool preview: totalBar.previewMs >= 0
                                    && (current || (win.phase === "idle" && index === 0))
                                readonly property real target: preview
                                    ? Math.max(0, Math.min(1, (totalBar.previewMs - modelData.start) / modelData.ms)) : done
                                readonly property real lo: Math.min(done, target)
                                readonly property real hi: Math.max(done, target)
                                readonly property color fill: win.mix(theme.muted, theme.text, 0.6)
                                Item {
                                    anchors.fill: parent
                                    visible: (pill.current || pill.preview) && pill.hi > 0
                                    layer.enabled: true
                                    layer.effect: MultiEffect {
                                        maskEnabled: true
                                        maskSource: pillMask
                                    }
                                    Rectangle {
                                        height: parent.height
                                        width: parent.width * pill.lo
                                        color: pill.fill
                                    }
                                    Rectangle {
                                        height: parent.height
                                        x: parent.width * pill.lo
                                        width: parent.width * (pill.hi - pill.lo)
                                        color: win.mix(pill.fill, pill.color, 0.5)
                                    }
                                }
                                // Cliquer : aller au début de cette répétition.
                                // Zone élargie à la hauteur de la barre et à
                                // la moitié des écarts (pastilles étroites).
                                MouseArea {
                                    anchors.fill: parent
                                    anchors.leftMargin: -totalBar.pillGap / 2
                                    anchors.rightMargin: -totalBar.pillGap / 2
                                    anchors.topMargin: -(totalBar.height - totalBar.pillH) / 2
                                    anchors.bottomMargin: -(totalBar.height - totalBar.pillH) / 2
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onContainsMouseChanged: {
                                        if (containsMouse)
                                            totalBar.hoverIdx = pill.index
                                        else if (totalBar.hoverIdx === pill.index)
                                            totalBar.hoverIdx = -1
                                    }
                                    onClicked: win.jumpTo(pill.modelData.b, pill.modelData.r, pill.modelData.from)
                                }
                                Item {
                                    id: pillMask
                                    anchors.fill: parent
                                    visible: false
                                    layer.enabled: true
                                    Rectangle {
                                        anchors.fill: parent
                                        topLeftRadius: pill.leftR; bottomLeftRadius: pill.leftR
                                        topRightRadius: pill.rightR; bottomRightRadius: pill.rightR
                                    }
                                }
                            }
                        }
                    }

                    Label {
                        id: timeLabel
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        // Largeur du temps total : les pastilles ne bougent pas
                        // quand les chiffres changent.
                        width: timeMetrics.advanceWidth
                        horizontalAlignment: Text.AlignRight
                        text: win.fmt(totalBar.remainingMs)
                        color: theme.text
                        // Estompé en pause, comme le grand chiffre
                        opacity: !win.running && win.phase === "run" ? 0.5 : 1
                        Behavior on opacity { NumberAnimation { duration: 150 } }
                        font.pixelSize: Math.max(12, 16 * dial.g.b)
                        font.features: { "tnum": 1 }
                        TextMetrics {
                            id: timeMetrics
                            font: timeLabel.font
                            text: win.fmt(win.totalMs)
                        }
                    }

                    // Infobulle de la pastille survolée : son bloc et sa répétition.
                    Tip {
                        readonly property var pill: totalBar.pills[totalBar.hoverIdx] ?? null
                        visible: pill !== null
                        textAlignment: Text.AlignHCenter
                        // Centrée au-dessus de la pastille survolée
                        x: pill === null ? 0 : totalBar.pillsW * (pill.start + pill.ms / 2) / win.totalMs
                           + totalBar.hoverIdx * totalBar.pillGap + pill.g * totalBar.blockGap - width / 2
                        text: {
                            win.editsVersion
                            if (!pill)
                                return ""
                            const name = blockModel.get(pill.b).name
                            return (name !== "" ? name : "Bloc " + (pill.b + 1)) + "\nRépétition " + pill.r + "/" + win.blockRounds(pill.b)
                        }
                        delay: 600
                    }
                }

                // Boutons (réduits avec le grand anneau en petite fenêtre)
                RowLayout {
                    scale: dial.g.b
                    transformOrigin: Item.TopLeft
                    x: dial.cx - width * scale / 2
                    y: dial.buttonsTop
                    spacing: 16

                    RoundButton {
                        id: resetBtn
                        implicitWidth: 56; implicitHeight: 56
                        enabled: win.phase !== "idle"
                        focusPolicy: Qt.NoFocus
                        onClicked: win.reset()
                        Tip {
                            visible: parent.hovered
                            text: "Remettre à zéro (R)"
                        }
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
                        Tip {
                            visible: parent.hovered
                            text: win.running ? "Pause (Espace)"
                            : win.phase === "done" ? "Recommencer (Espace)" : "Démarrer (Espace)"
                        }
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
                                    strokeColor: "transparent"; fillColor: theme.onColor(win.phaseColor)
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
                                Rectangle { width: 7; height: 26; radius: 2; color: theme.onColor(win.phaseColor) }
                                Rectangle { width: 7; height: 26; radius: 2; color: theme.onColor(win.phaseColor) }
                            }
                        }
                    }

                    RoundButton {
                        id: nextBtn
                        implicitWidth: 56; implicitHeight: 56
                        enabled: win.totalMs > 0
                        focusPolicy: Qt.NoFocus
                        onClicked: win.skip()
                        Tip {
                            visible: parent.hovered
                            text: "Étape suivante (N)"
                        }
                        background: Rectangle {
                            radius: width / 2
                            color: nextBtn.down ? Qt.lighter(theme.surface, 1.4)
                                 : nextBtn.hovered ? Qt.lighter(theme.surface, 1.2) : theme.surface
                        }
                        // Triangle et barre (passer à la suite)
                        contentItem: Shape {
                            opacity: nextBtn.enabled ? 1 : 0.35
                            preferredRendererType: Shape.CurveRenderer
                            ShapePath {
                                strokeColor: "transparent"; fillColor: theme.text
                                startX: 21; startY: 19
                                PathLine { x: 33; y: 28 }
                                PathLine { x: 21; y: 37 }
                                PathLine { x: 21; y: 19 }
                            }
                            ShapePath {
                                strokeColor: theme.text; strokeWidth: 3
                                capStyle: ShapePath.RoundCap
                                startX: 36; startY: 20
                                PathLine { x: 36; y: 36 }
                            }
                        }
                    }
                }
            }

            // Espace en trop sous le minuteur (fenêtre large)
            Item { Layout.fillHeight: true; visible: win.wide }
        }

        // ---- Blocs et réglages --------------------------------------------
        ColumnLayout {
            Layout.fillWidth: !win.wide
            Layout.fillHeight: true
            Layout.preferredWidth: win.wide ? Math.min(480, win.width * 0.45) : -1
            Layout.alignment: Qt.AlignTop
            spacing: 12

            // ---- Séance : titre et durée ------------------------------------
            RowLayout {
                id: sessionHeader
                Layout.fillWidth: true
                spacing: 4
                // « Séance » à gauche, sa durée totale à droite, centrés sur la
                // hauteur des pictos du minuteur.
                RowLayout {
                    id: sessionTitleCol
                    Layout.fillWidth: true
                    Layout.alignment: Qt.AlignTop
                    Layout.leftMargin: 8
                    Layout.topMargin: Math.max(0, (36 - sessionTitleCol.implicitHeight) / 2)
                    spacing: 10
                    Label {
                        id: sessionTitle
                        Layout.alignment: Qt.AlignBaseline
                        text: "Séance"
                        color: theme.text
                        font.pixelSize: 17
                        font.weight: Font.DemiBold
                    }
                    Item { Layout.fillWidth: true }
                    // Durée totale : à l'aplomb des durées des blocs et étapes
                    Label {
                        Layout.alignment: Qt.AlignBaseline
                        Layout.rightMargin: 8
                        text: win.fmt(win.totalMs)
                        color: theme.text
                        font.pixelSize: 17
                        font.features: { "tnum": 1 }
                    }
                }
            }

            // ---- Blocs et étapes : lignes simples, un clic ouvre l'édition ----
            Flickable {
                id: blocksView
                Layout.fillWidth: true
                Layout.fillHeight: true
                // Marge en haut, reprise sur l'espace au-dessus : le premier bloc
                // glissé vers le haut n'est pas rogné
                readonly property int headroom: win.dragPlay + 4
                Layout.topMargin: -headroom
                contentHeight: blocksCol.implicitHeight + headroom
                clip: true
                boundsBehavior: Flickable.StopAtBounds
                interactive: contentHeight > height
                ScrollBar.vertical: ScrollBar { policy: blocksView.interactive ? ScrollBar.AsNeeded : ScrollBar.AlwaysOff }

                ColumnLayout {
                    id: blocksCol
                    y: blocksView.headroom
                    width: blocksView.width
                    spacing: 14

                    Repeater {
                        id: blockRepeater
                        model: blockModel

                        delegate: Item {
                            id: blockItem
                            required property int index
                            required property string name
                            required property int rounds
                            required property int prep
                            required property var steps
                            Layout.fillWidth: true
                            implicitHeight: blockCol.implicitHeight

                            // Glissé par son en-tête : le bloc entier suit la
                            // souris, au-dessus des autres. « dragTop » : où
                            // est son haut ; « y » reste sa place dans la liste.
                            property bool dragging: false
                            property real dragTop: 0
                            z: dragging ? 1 : 0
                            transform: Translate { y: blockItem.dragging ? blockItem.dragTop - blockItem.y : 0 }

                            Rectangle {
                                anchors.fill: parent
                                // Pas de débord sur les côtés : la liste le rognerait
                                anchors.topMargin: -4
                                anchors.bottomMargin: -4
                                visible: blockItem.dragging
                                radius: 10
                                // Détaché par un fond plus clair et un filet, sans ombre
                                color: Qt.lighter(theme.bg, 1.06)
                                border.width: 1
                                border.color: theme.track
                            }

                            ColumnLayout {
                            id: blockCol
                            width: parent.width
                            spacing: 4

                            // En-tête du bloc : nom, répétitions et préparation initiale.
                            // Clic : édition du bloc. Glisser : le déplacer.
                            Rectangle {
                                id: blockHead
                                Layout.fillWidth: true
                                // Nom long : sur deux lignes (voir blockName)
                                readonly property real titleH: Math.max(34, blockName.implicitHeight + 14)
                                readonly property string prepText: blockItem.prep > 0
                                    ? "Préparation initiale de " + win.fmt(blockItem.prep * 1000) : ""
                                readonly property string subtitle: {
                                    const times = blockItem.rounds > 1 ? blockItem.rounds + " répétitions" : ""
                                    if (prepText === "")
                                        return times
                                    return prepText + (times !== "" ? ", puis " + times : "")
                                }
                                implicitHeight: titleH + (subtitle !== "" ? 14 : 0)
                                radius: 8
                                // Glissé : le fond du bloc entier suffit
                                color: !blockItem.dragging && headMouse.containsMouse ? theme.line : "transparent"
                                MouseArea {
                                    id: headMouse
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    // Le bloc change de place avec son voisin
                                    // quand son bord passe le milieu de
                                    // celui-ci : pas d'aller-retour, même avec
                                    // des hauteurs différentes.
                                    property real pressY: 0
                                    property real grabY: 0      // souris sous le haut du bloc
                                    preventStealing: true
                                    // Doigt : clic ; main sur la poignée : glisser
                                    cursorShape: blockItem.dragging ? Qt.ClosedHandCursor
                                                 : !win.sessionActive && mouseX < 24 ? Qt.OpenHandCursor : Qt.PointingHandCursor
                                    // Soulevé sans bouger : appui prolongé
                                    function lift() {
                                        if (win.sessionActive)
                                            return
                                        blockItem.dragTop = blockItem.y
                                        blockItem.dragging = true
                                    }
                                    pressAndHoldInterval: win.holdDelay
                                    onPressAndHold: if (!blockItem.dragging) lift()
                                    onPressed: (mouse) => {
                                        pressY = mapToItem(null, mouse.x, mouse.y).y
                                        grabY = mapToItem(blocksCol, mouse.x, mouse.y).y - blockItem.y
                                        blockItem.dragging = false
                                    }
                                    onPositionChanged: (mouse) => {
                                        if (!pressed || win.sessionActive)
                                            return
                                        if (!blockItem.dragging && Math.abs(mapToItem(null, mouse.x, mouse.y).y - pressY) < 6)
                                            return
                                        // Bornée à la liste, à un petit jeu près : le
                                        // premier et le dernier bougent aussi
                                        const last = blockRepeater.itemAt(blockModel.count - 1)
                                        const top = Math.max(-win.dragPlay, Math.min(last.y + last.height - blockItem.height + win.dragPlay,
                                            mapToItem(blocksCol, mouse.x, mouse.y).y - grabY))
                                        blockItem.dragTop = top
                                        blockItem.dragging = true
                                        const i = blockItem.index
                                        const prev = i > 0 ? blockRepeater.itemAt(i - 1) : null
                                        const next = i < blockModel.count - 1 ? blockRepeater.itemAt(i + 1) : null
                                        if (prev && top < prev.y + prev.height / 2)
                                            blockModel.move(i, i - 1, 1)
                                        else if (next && top + blockItem.height > next.y + next.height / 2)
                                            blockModel.move(i, i + 1, 1)
                                        else
                                            return
                                        blocksCol.ensurePolished()
                                    }
                                    onReleased: (mouse) => {
                                        if (blockItem.dragging)
                                            win.edited()
                                        else if (contains(Qt.point(mouse.x, mouse.y)))
                                            blockEditor.openEdit(blockItem.index)
                                        blockItem.dragging = false
                                    }
                                    onCanceled: blockItem.dragging = false
                                }
                                RowLayout {
                                    anchors.left: parent.left
                                    anchors.right: parent.right
                                    anchors.top: parent.top
                                    height: blockHead.titleH
                                    anchors.rightMargin: 8
                                    // Poignée, dans la colonne de celles des étapes
                                    Item {
                                        Layout.preferredWidth: 24
                                        Layout.fillHeight: true
                                        opacity: win.sessionActive ? 0.25 : 0.5   // reste discret, même au survol
                                        Grid {
                                            anchors.centerIn: parent
                                            columns: 2
                                            spacing: 3
                                            Repeater {
                                                model: 6
                                                Rectangle { width: 3; height: 3; radius: 1.5; color: theme.muted }
                                            }
                                        }
                                    }
                                    Label {
                                        id: blockName
                                        wrapMode: Text.Wrap
                                        maximumLineCount: 2
                                        text: blockItem.name !== "" ? blockItem.name : "Bloc " + (blockItem.index + 1)
                                        // En séance, seul le bloc en cours reste marqué
                                        color: win.phase === "run" && win.block !== blockItem.index ? theme.muted : theme.text
                                        font.pixelSize: 13
                                        font.weight: Font.DemiBold
                                        font.capitalization: Font.AllUppercase
                                        font.letterSpacing: 1
                                        elide: Text.ElideRight
                                        Layout.fillWidth: true
                                    }
                                    // Durée du bloc : en gris (un total), à l'aplomb des
                                    // durées des étapes
                                    Label {
                                        text: { win.editsVersion; return win.fmt(win.blockDurationMs(blockItem.index)) }
                                        color: theme.muted
                                        font.pixelSize: 15
                                        font.features: { "tnum": 1 }
                                    }
                                }

                                // Sous-titre du bloc : la préparation initiale
                                // (une fois), puis le nombre de répétitions, qui
                                // ne porte que sur les étapes.
                                Item {
                                    id: prepRow
                                    visible: blockHead.subtitle !== ""
                                    x: 25
                                    anchors.bottom: parent.bottom
                                    anchors.bottomMargin: 4
                                    width: prepLabel.implicitWidth + 8
                                    height: 18
                                    // En cours : une pastille devant la préparation,
                                    // comme celle des étapes. Dans la marge : le
                                    // texte reste aligné sur le titre.
                                    Rectangle {
                                        visible: win.phase === "run" && win.block === blockItem.index
                                                 && win.seq[win.seqPos] === -1
                                        x: -7
                                        anchors.verticalCenter: parent.verticalCenter
                                        width: 7; height: 7; radius: 3.5
                                        color: win.colorOf("prep")
                                    }
                                    Label {
                                        id: prepLabel
                                        x: 4
                                        anchors.verticalCenter: parent.verticalCenter
                                        text: blockHead.subtitle
                                        color: theme.muted
                                        font.pixelSize: 13
                                        font.features: { "tnum": 1 }
                                    }
                                }
                            }

                            ListView {
                                id: stepList
                                Layout.fillWidth: true
                                Layout.preferredHeight: contentHeight
                                interactive: false
                                spacing: 4
                                model: blockItem.steps
                                moveDisplaced: Transition { NumberAnimation { property: "y"; duration: 140; easing.type: Easing.OutQuad } }
                                displaced: Transition { NumberAnimation { property: "y"; duration: 140; easing.type: Easing.OutQuad } }
                                delegate: StepRow {
                                    blockIndex: blockItem.index
                                    stepModel: blockItem.steps
                                    list: stepList
                                }
                            }

                            FlatButton {
                                Layout.fillWidth: true
                                implicitHeight: 34
                                leftPadding: 33          // « + » dans la colonne des pastilles
                                textAlign: Text.AlignLeft
                                text: "+   Ajouter une étape"
                                ghost: true
                                textSize: 15
                                tint: theme.muted
                                enabled: !win.sessionActive
                                onClicked: editor.openNew(blockItem.index)
                            }
                            }
                        }
                    }

                    FlatButton {
                        Layout.fillWidth: true
                        implicitHeight: 34
                        leftPadding: 8
                        textAlign: Text.AlignLeft
                        text: "+   Ajouter des blocs"
                        ghost: true
                        textSize: 15
                        tint: theme.muted
                        enabled: !win.sessionActive
                        onClicked: win.savedBlocks.length > 0 ? addDialog.open() : blockEditor.openNew()
                    }
                }
            }
        }
    }

    // ---- Ligne d'étape : ⋮⋮ ●  Libellé ……… 0:50 (type : la pastille) ------
    // Clic : édition. Glisser la ligne : la déplacer (dans son bloc).
    component StepRow: Item {
        id: wrapper
        required property int index
        required property string label
        required property string type
        required property int seconds
        property int blockIndex
        property var stepModel
        property ListView list

        width: list ? list.width : 0
        height: 34

        // Glissée : la ligne suit la souris, au-dessus des autres. « dragTop » :
        // où est son haut ; « y » reste sa place dans la liste.
        property real dragTop: 0
        z: rowMouse.dragging ? 2 : 1
        transform: Translate { y: rowMouse.dragging ? wrapper.dragTop - wrapper.y : 0 }

        // Étape en cours de lecture
        readonly property bool current: win.phase === "run" && win.block === blockIndex
                                        && win.seq[win.seqPos] === index

        Rectangle {
            id: row
            anchors.fill: parent
            radius: 8
            // Glissée : même aspect qu'un bloc glissé
            border.width: rowMouse.dragging ? 1 : 0
            border.color: theme.track
            color: rowMouse.dragging ? Qt.lighter(theme.bg, 1.06)
                 : wrapper.current ? Qt.alpha(win.colorOf(wrapper.type), 0.12)
                 : rowMouse.containsMouse ? theme.line : "transparent"

            MouseArea {
                id: rowMouse
                // Toute la ligne se glisse pour la déplacer : elle reste dans
                // la liste et prend la place dont elle couvre plus de la
                // moitié (les lignes ont toutes la même hauteur). Clic sans
                // bouger : édition.
                property bool dragging: false
                property real pressY: 0
                property real grabY: 0      // souris sous le haut de la ligne
                anchors.fill: parent
                hoverEnabled: true
                preventStealing: true
                // Doigt : clic ; main sur la poignée : glisser
                cursorShape: win.sessionActive ? Qt.ArrowCursor : dragging ? Qt.ClosedHandCursor
                             : mouseX < 24 ? Qt.OpenHandCursor : Qt.PointingHandCursor
                // Soulevée sans bouger : appui prolongé
                function lift() {
                    if (win.sessionActive)
                        return
                    wrapper.dragTop = wrapper.y
                    dragging = true
                }
                pressAndHoldInterval: win.holdDelay
                onPressAndHold: if (!dragging) lift()
                onPressed: (mouse) => {
                    pressY = mapToItem(null, mouse.x, mouse.y).y
                    grabY = mapToItem(wrapper.list.contentItem, mouse.x, mouse.y).y - wrapper.y
                    dragging = false
                }
                onPositionChanged: (mouse) => {
                    if (!pressed || win.sessionActive)
                        return
                    if (!dragging && Math.abs(mapToItem(null, mouse.x, mouse.y).y - pressY) < 6)
                        return
                    const step = wrapper.height + wrapper.list.spacing
                    const top = Math.max(-win.dragPlay, Math.min((wrapper.stepModel.count - 1) * step + win.dragPlay,
                        mapToItem(wrapper.list.contentItem, mouse.x, mouse.y).y - grabY))
                    wrapper.dragTop = top
                    dragging = true
                    const to = Math.round(top / step)
                    if (to !== wrapper.index) {
                        wrapper.stepModel.move(wrapper.index, to, 1)
                        wrapper.list.forceLayout()
                    }
                }
                onReleased: (mouse) => {
                    if (dragging)
                        win.edited()
                    else if (contains(Qt.point(mouse.x, mouse.y)))
                        editor.openEdit(wrapper.blockIndex, wrapper.index)
                    dragging = false
                }
                onCanceled: dragging = false
            }

            RowLayout {
                anchors.fill: parent
                anchors.rightMargin: 8
                spacing: 10

                // Poignée (six points) : repère visuel, toute la ligne se glisse
                Item {
                    Layout.preferredWidth: 24
                    Layout.fillHeight: true
                    opacity: win.sessionActive ? 0.25 : (rowMouse.containsMouse ? 1 : 0.5)

                    Grid {
                        anchors.centerIn: parent
                        columns: 2
                        spacing: 3
                        Repeater {
                            model: 6
                            Rectangle { width: 3; height: 3; radius: 1.5; color: theme.muted }
                        }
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

    // Petit bouton rond à picto (activé / coupé), sans texte.
    component IconToggle: RoundButton {
        id: it
        property bool on: true
        property string tip
        signal flipped()
        default property alias glyph: iconBox.data
        implicitWidth: 36; implicitHeight: 36
        padding: 0
        focusPolicy: Qt.NoFocus
        onClicked: flipped()
        Tip {
            visible: parent.hovered && tip !== ""
            text: tip
            delay: 400
        }
        background: Rectangle {
            radius: width / 2
            color: it.down ? theme.track : it.hovered ? theme.hover : "transparent"
        }
        contentItem: Item { id: iconBox }
    }

    // Curseur vertical du volume, sous le haut-parleur. Reste ouvert tant que
    // la souris est sur le picto ou sur lui, ou que le curseur est tenu.
    component VolumePopup: Popup {
        id: vp
        property bool anchorHovered: false
        property bool voice: false   // volume de la voix plutôt que des bips
        padding: 0
        width: 44
        height: 168
        closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutsideParent
        background: Rectangle { radius: 12; color: theme.surface; border.width: 1; border.color: theme.line }
        Timer {
            interval: 350
            running: vp.opened && !vp.anchorHovered && !overPopup.hovered && !volumeSlider.pressed
            onTriggered: vp.close()
        }
        contentItem: Item {
            HoverHandler { id: overPopup }
            WheelHandler {
                acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
                onWheel: event => win.wheelVolume(event, vp.voice)
            }
            Label {
                anchors { top: parent.top; topMargin: 8; horizontalCenter: parent.horizontalCenter }
                text: Math.round(win.levelOf(vp.voice) * 100)
                color: theme.muted
                font.pixelSize: 12
            }
            Slider {
                id: volumeSlider
                anchors { fill: parent; topMargin: 28; bottomMargin: 8 }
                orientation: Qt.Vertical
                focusPolicy: Qt.NoFocus
                padding: 0
                value: win.levelOf(vp.voice)
                onMoved: win.setVolume(value, vp.voice)
                // Au relâchement : un bip pour juger du volume
                onPressedChanged: if (!pressed && !vp.voice && settings.sounds) restSound.play()
                background: Rectangle {
                    x: (volumeSlider.width - width) / 2
                    y: 7
                    width: 4; height: volumeSlider.height - 14; radius: 2
                    color: theme.track
                    Rectangle {
                        y: volumeSlider.visualPosition * parent.height
                        width: parent.width; height: parent.height - y; radius: 2
                        color: theme.accent
                    }
                }
                handle: Rectangle {
                    x: (volumeSlider.width - width) / 2
                    y: volumeSlider.visualPosition * (volumeSlider.height - height)
                    width: 14; height: 14; radius: 7
                    color: theme.accent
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
        property int textAlign: Text.AlignHCenter
        property int textSize: 14
        property bool ghost: false
        flat: true
        HoverHandler { enabled: fb.enabled; cursorShape: Qt.PointingHandCursor }
        focusPolicy: Qt.NoFocus
        implicitHeight: 40
        leftPadding: 14
        rightPadding: 14
        contentItem: Label {
            text: fb.text
            color: fb.primary && fb.enabled ? theme.onAccent : fb.tint
            opacity: fb.enabled ? 1 : 0.4
            font.pixelSize: fb.textSize
            font.weight: fb.primary ? Font.DemiBold : Font.Normal
            horizontalAlignment: fb.textAlign
            verticalAlignment: Text.AlignVCenter
        }
        background: Rectangle {
            radius: 8
            color: fb.primary && fb.enabled ? (fb.down ? Qt.darker(theme.accent, 1.2) : fb.hovered ? Qt.lighter(theme.accent, 1.1) : theme.accent)
                 : fb.down ? theme.track : fb.ghost ? (fb.hovered ? theme.line : "transparent")
                 : fb.hovered ? theme.track : theme.line
        }
    }

    // Infobulle arrondie comme les autres composants.
    component Tip: ToolTip {
        id: tp
        property int textAlignment: Text.AlignLeft
        padding: 8
        contentItem: Label { text: tp.text; color: theme.text; font.pixelSize: 13; wrapMode: Text.Wrap; horizontalAlignment: tp.textAlignment }
        background: Rectangle { radius: 8; color: theme.surface; border.width: 1; border.color: theme.line }
    }

    // Champ texte sans cadre : même fond arrondi que les autres contrôles,
    // un liseré d'accent discret au focus.
    component FlatField: TextField {
        id: ff
        color: theme.text
        placeholderTextColor: theme.muted
        selectionColor: theme.accent
        selectedTextColor: theme.onAccent
        implicitHeight: 40
        leftPadding: 12
        rightPadding: 12
        topPadding: 0
        bottomPadding: 0
        verticalAlignment: TextInput.AlignVCenter
        background: Rectangle {
            radius: 8
            color: theme.line
            border.width: ff.activeFocus ? 1.5 : 0
            border.color: Qt.alpha(theme.accent, 0.6)
        }
    }

    // Champ numérique sans cadre : fond teinté arrondi, +/- discrets.
    component FlatSpin: SpinBox {
        id: fs
        implicitHeight: 40
        leftPadding: 40
        rightPadding: 40
        background: Rectangle { radius: 8; color: theme.line; border.width: fs.activeFocus ? 1.5 : 0; border.color: Qt.alpha(theme.accent, 0.6) }
        contentItem: TextInput {
            text: fs.displayText
            font: fs.font
            color: theme.text
            selectionColor: theme.accent
            selectedTextColor: theme.onAccent
            horizontalAlignment: Qt.AlignHCenter
            verticalAlignment: Qt.AlignVCenter
            readOnly: !fs.editable
            validator: fs.validator
            inputMethodHints: Qt.ImhFormattedNumbersOnly
        }
        up.indicator: Rectangle {
            x: fs.width - width - 3
            y: 3; height: fs.height - 6; width: 34; radius: 8
            color: fs.up.pressed ? theme.track : fs.up.hovered ? theme.bg : "transparent"
            Label { anchors.centerIn: parent; text: "+"; font.pixelSize: 18; color: theme.text; opacity: fs.enabled ? 1 : 0.4 }
        }
        down.indicator: Rectangle {
            x: 3; y: 3; height: fs.height - 6; width: 34; radius: 8
            color: fs.down.pressed ? theme.track : fs.down.hovered ? theme.bg : "transparent"
            Label { anchors.centerIn: parent; text: "−"; font.pixelSize: 18; color: theme.text; opacity: fs.enabled ? 1 : 0.4 }
        }
    }

    // Fenêtre modale commune (fond, voile, position). Un clic à côté la
    // ferme, sauf juste après l'ouverture : le second clic d'un double-clic
    // (sur une étape, un bloc) ne la referme pas.
    component ModalPopup: Popup {
        id: mp
        modal: true
        focus: true
        anchors.centerIn: Overlay.overlay
        width: Math.min(win.width - 40, 480)
        padding: 20
        onAboutToShow: justOpened.restart()
        Timer { id: justOpened; interval: 500 }
        closePolicy: Popup.CloseOnEscape | (justOpened.running ? 0 : Popup.CloseOnReleaseOutside)
        Overlay.modal: Rectangle { color: "#99000000" }
        background: Rectangle { radius: 12; color: theme.surface }
    }

    component FieldLabel: Label {
        color: theme.muted
        font.pixelSize: 13
        Layout.bottomMargin: -8
    }

    // Boutons d'une fenêtre : Supprimer à gauche ; Annuler puis l'action
    // principale tout à droite.
    component DialogButtons: RowLayout {
        id: db
        property string primaryText: "Enregistrer"
        property bool canDelete: false
        property string deleteText: "Supprimer"
        property bool primaryEnabled: true
        signal deleteClicked()
        signal cancelClicked()
        signal primaryClicked()
        Layout.fillWidth: true
        Layout.topMargin: 6
        spacing: 8
        FlatButton {
            text: db.deleteText
            tint: theme.danger
            visible: db.canDelete
            onClicked: db.deleteClicked()
        }
        Item { Layout.fillWidth: true }
        FlatButton { text: "Annuler"; onClicked: db.cancelClicked() }
        FlatButton { text: db.primaryText; primary: true; enabled: db.primaryEnabled; onClicked: db.primaryClicked() }
    }

    // ---- Édition d'une étape ---------------------------------------------
    ModalPopup {
        id: editor

        property int blockIndex: 0
        property int editIndex: -1      // -1 : nouvelle étape
        property string draftType: "work"
        property var original: null     // étape à l'ouverture
        // Rien à enregistrer tant que rien ne diffère (saisie comprise)
        readonly property bool changed: editIndex < 0 || original === null
            || labelField.text.trim() !== original.label || draftType !== original.type
            || durationSpin.typed !== original.seconds

        function openEdit(b, i) {
            const s = win.stepsOf(b).get(i)
            original = { label: s.label, type: s.type, seconds: s.seconds }
            blockIndex = b
            editIndex = i
            labelField.text = s.label
            draftType = s.type
            durationSpin.value = s.seconds
            open()
        }
        function openNew(b) {
            blockIndex = b
            editIndex = -1
            labelField.text = ""
            draftType = "work"
            durationSpin.value = 30
            open()
        }
        function save() {
            durationSpin.commit()
            const step = { label: labelField.text.trim(), type: draftType, seconds: durationSpin.value }
            const steps = win.stepsOf(blockIndex)
            if (editIndex < 0)
                steps.append(step)
            else
                steps.set(editIndex, step)
            win.edited()
            close()
        }
        function remove() {
            win.stepsOf(blockIndex).remove(editIndex)
            win.edited()
            close()
        }

        onOpened: labelField.forceActiveFocus()

        contentItem: ColumnLayout {
            spacing: 14

            Label {
                text: editor.editIndex < 0 ? "Créer une étape" : "Modifier l'étape"
                color: theme.text
                font.pixelSize: 17
                font.weight: Font.DemiBold
            }

            FieldLabel { text: "Libellé" }
            FlatField {
                id: labelField
                Layout.fillWidth: true
                Layout.preferredWidth: 0
                placeholderText: win.typeName(editor.draftType)
                font.pixelSize: 15
                selectByMouse: true
                onAccepted: editor.save()
            }

            FieldLabel { text: "Type" }
            // Sélecteur de type : boutons directement sur le fond.
            GridLayout {
                Layout.fillWidth: true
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
                        Layout.preferredWidth: 0
                        implicitHeight: 40
                        leftPadding: 14
                        focusPolicy: Qt.NoFocus
                        onClicked: editor.draftType = modelData.key
                        contentItem: RowLayout {
                            spacing: 8
                            Rectangle { width: 10; height: 10; radius: 5; color: win.colorOf(typeBtn.modelData.key) }
                            Label {
                                text: typeBtn.modelData.name
                                color: typeBtn.selected ? theme.text : theme.muted
                                font.pixelSize: 14
                                font.weight: typeBtn.selected ? Font.DemiBold : Font.Normal
                            }
                            Item { Layout.fillWidth: true }
                        }
                        background: Rectangle {
                            radius: 8
                            color: typeBtn.selected ? theme.bg
                                 : typeBtn.hovered ? theme.track : theme.line
                        }
                    }
                }
            }

            FieldLabel { text: "Durée" }
            RowLayout {
                spacing: 10
                FlatSpin {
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
                    // Valeur affichée, saisie non confirmée comprise
                    readonly property int typed: valueFromText(contentItem.text, locale)
                    // Valide une saisie au clavier pas encore confirmée.
                    function commit() {
                        if (contentItem && contentItem.text !== undefined)
                            value = valueFromText(contentItem.text, locale)
                    }
                    Keys.onReturnPressed: editor.save()
                    Keys.onEnterPressed: editor.save()
                }
                Label {
                    visible: durationSpin.value === 0
                    text: "étape sautée"
                    color: theme.muted
                    font.pixelSize: 13
                }
            }

            DialogButtons {
                primaryText: "Enregistrer"
                primaryEnabled: editor.changed
                canDelete: editor.editIndex >= 0 && !win.sessionActive
                           && editor.opened && win.stepsOf(editor.blockIndex).count > 1
                onDeleteClicked: editor.remove()
                onCancelClicked: editor.close()
                onPrimaryClicked: editor.save()
            }
        }
    }

    // ---- Édition d'un bloc -----------------------------------------------
    ModalPopup {
        id: blockEditor

        property int editIndex: -1      // -1 : nouveau bloc
        property string oldName: ""     // nom à l'ouverture
        property bool kept: false       // bloc de la bibliothèque
        property int oldRounds: 1
        property int oldPrep: 0
        readonly property bool changed: editIndex < 0 || name !== oldName
            || roundsSpin.typed !== oldRounds || prepSpin.typed !== oldPrep
        readonly property string name: nameField.text.trim()
        // Nom d'un autre bloc gardé : refusé
        readonly property bool clash: {
            win.savedBlocks
            return name.toLowerCase() !== oldName.toLowerCase() && win.findSavedBlock(name) >= 0
        }
        // Un bloc gardé reste nommé
        readonly property bool valid: !clash && !(kept && name === "")

        function openEdit(b) {
            const blk = blockModel.get(b)
            editIndex = b
            oldName = blk.name
            oldRounds = blk.rounds
            oldPrep = blk.prep
            kept = win.findSavedBlock(blk.name) >= 0
            nameField.text = blk.name
            roundsSpin.value = blk.rounds
            prepSpin.value = blk.prep
            open()
        }
        property string defaultName: ""  // nom d'un nouveau bloc laissé sans nom
        function openNew() {
            const taken = win.blocksList().map(b => b.name.toLowerCase())
            let n = blockModel.count + 1
            while (win.findSavedBlock("Bloc " + n) >= 0 || taken.includes("bloc " + n))
                n++
            defaultName = "Bloc " + n
            editIndex = -1
            oldName = ""
            kept = false
            nameField.text = ""
            roundsSpin.value = 1
            prepSpin.value = 0
            open()
        }
        function save() {
            if (!valid)
                return
            roundsSpin.commit()
            prepSpin.commit()
            const b = editIndex < 0 ? blockModel.count : editIndex
            if (editIndex < 0) {
                blockModel.append({
                    name: name !== "" ? name : defaultName, rounds: roundsSpin.value, prep: prepSpin.value,
                    steps: [{ label: "", type: "work", seconds: 30 }]
                })
            } else {
                blockModel.setProperty(editIndex, "name", name)
                blockModel.setProperty(editIndex, "rounds", roundsSpin.value)
                blockModel.setProperty(editIndex, "prep", prepSpin.value)
            }
            // Un nouveau bloc est gardé d'office
            if (editIndex < 0)
                win.keepBlock(win.blocksList()[b], "")
            else if (kept)
                win.keepBlock(win.blocksList()[b], oldName)
            win.edited()
            close()
        }
        // Copie gardée, placée après le bloc (qui reste tel quel), avec ce
        // qui est saisi ; la fenêtre passe à la copie, pour la renommer.
        function duplicate() {
            roundsSpin.commit()
            prepSpin.commit()
            const base = name !== "" ? name : "Bloc " + (editIndex + 1)
            const copy = win.blockEntry(win.freeBlockName(base), roundsSpin.value, prepSpin.value,
                                        win.blocksList()[editIndex].steps)
            const at = editIndex + 1
            blockModel.insert(at, copy)
            win.keepBlock(copy, "")
            win.edited()
            openEdit(at)
        }
        function remove() {
            blockModel.remove(editIndex)
            win.edited()
            close()
        }

        onOpened: nameField.forceActiveFocus()

        contentItem: ColumnLayout {
            spacing: 14

            Label {
                text: blockEditor.editIndex < 0 ? "Créer un bloc" : "Modifier le bloc"
                color: theme.text
                font.pixelSize: 17
                font.weight: Font.DemiBold
            }

            FieldLabel { text: "Nom" }
            FlatField {
                id: nameField
                Layout.fillWidth: true
                Layout.preferredWidth: 0
                placeholderText: blockEditor.editIndex < 0 ? blockEditor.defaultName : "Bloc " + (blockEditor.editIndex + 1)
                font.pixelSize: 15
                selectByMouse: true
                onAccepted: blockEditor.save()
            }

            RowLayout {
                Layout.fillWidth: true
                spacing: 16
                ColumnLayout {
                    spacing: 14
                    FieldLabel { text: "Répétitions" }
                    FlatSpin {
                        id: roundsSpin
                        readonly property int typed: valueFromText(contentItem.text, locale)
                        from: 1
                        to: 99
                        editable: true
                        implicitWidth: 150
                        font.pixelSize: 15
                        validator: RegularExpressionValidator { regularExpression: /^\d{1,2}$/ }
                        function commit() {
                            if (contentItem && contentItem.text !== undefined)
                                value = Math.max(1, valueFromText(contentItem.text, locale))
                        }
                        Keys.onReturnPressed: blockEditor.save()
                        Keys.onEnterPressed: blockEditor.save()
                    }
                }
                ColumnLayout {
                    spacing: 14
                    FieldLabel { text: "Préparation initiale" }
                    FlatSpin {
                        id: prepSpin
                        readonly property int typed: valueFromText(contentItem.text, locale)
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
                        function commit() {
                            if (contentItem && contentItem.text !== undefined)
                                value = Math.max(0, valueFromText(contentItem.text, locale))
                        }
                        Keys.onReturnPressed: blockEditor.save()
                        Keys.onEnterPressed: blockEditor.save()
                    }
                }
            }

            Label {
                visible: blockEditor.clash
                Layout.fillWidth: true
                wrapMode: Text.WordWrap
                text: "Un bloc gardé porte déjà ce nom."
                color: theme.danger
                font.pixelSize: 13
            }

            FlatButton {
                visible: blockEditor.editIndex >= 0
                Layout.fillWidth: true
                enabled: !win.sessionActive
                text: "Dupliquer le bloc"
                onClicked: blockEditor.duplicate()
            }

            DialogButtons {
                primaryText: "Enregistrer"
                primaryEnabled: blockEditor.valid && blockEditor.changed
                deleteText: "Retirer de la séance"
                canDelete: blockEditor.editIndex >= 0 && !win.sessionActive && blockModel.count > 1
                onDeleteClicked: blockEditor.remove()
                onCancelClicked: blockEditor.close()
                onPrimaryClicked: blockEditor.save()
            }
        }
    }

    // ---- Ajouter des blocs -------------------------------------------------
    // Un clic sélectionne un bloc gardé (un ou plusieurs), « Ajouter » les
    // met dans la séance et ferme la fenêtre ;
    // la corbeille (au survol) le retire de la bibliothèque (« Annuler » jusqu'à la fermeture).
    ModalPopup {
        id: addDialog

        // Noms à supprimer : la suppression n'est faite qu'à la fermeture ;
        // d'ici là, « Annuler » sur la ligne.
        property var pending: []
        property var picked: []      // noms sélectionnés, dans l'ordre du clic
        function toggle(name) {
            picked = picked.includes(name) ? picked.filter(n => n !== name) : picked.concat(name)
        }
        function remove(name) {
            picked = picked.filter(n => n !== name)
            pending = pending.concat(name)
        }
        function undo(name) { pending = pending.filter(n => n !== name) }
        function commit() {
            if (pending.length > 0)
                win.storeSavedBlocks(win.savedBlocks.filter(b => !pending.includes(b.name)))
            pending = []
        }
        onClosed: commit()

        // Hauteur de la liste figée à l'ouverture : la fenêtre ne bouge pas
        // quand on supprime ou qu'on annule.
        property int rows: 0
        onAboutToShow: { commit(); picked = []; rows = win.savedBlocks.length }

        contentItem: ColumnLayout {
            spacing: 14

            Label {
                text: "Ajouter des blocs"
                color: theme.text
                font.pixelSize: 17
                font.weight: Font.DemiBold
            }

            ListView {
                id: savedList
                Layout.fillWidth: true
                // Place pour six lignes au moins (40, espacées de 6), davantage
                // s'il y a plus de blocs, dans la limite de la fenêtre
                Layout.preferredHeight: Math.min(46 * Math.max(6, addDialog.rows) - 6, win.height - 200)
                clip: true
                boundsBehavior: Flickable.StopAtBounds
                model: win.savedBlocks
                spacing: 6
                ScrollBar.vertical: ScrollBar { policy: savedList.contentHeight > savedList.height ? ScrollBar.AsNeeded : ScrollBar.AlwaysOff }

                delegate: Rectangle {
                    id: savedRow
                    required property int index
                    required property var modelData
                    width: savedList.width
                    readonly property bool deleted: addDialog.pending.includes(modelData.name)
                    readonly property bool picked: addDialog.picked.includes(modelData.name)
                    height: 40
                    radius: 8
                    color: picked ? Qt.alpha(theme.accent, 0.18)
                         : rowHover.hovered ? theme.line : "transparent"
                    HoverHandler { id: rowHover }

                    MouseArea {
                        id: savedMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        enabled: !savedRow.deleted
                        onClicked: {
                            addDialog.toggle(savedRow.modelData.name)
                        }
                    }
                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 8
                        anchors.rightMargin: 8
                        spacing: 8
                        // Rang dans l'ordre d'ajout (place réservée)
                        Rectangle {
                            readonly property int rank: addDialog.picked.indexOf(savedRow.modelData.name)
                            implicitWidth: 20; implicitHeight: 20; radius: 10
                            color: rank >= 0 ? theme.accent : "transparent"
                            Label {
                                anchors.centerIn: parent
                                text: parent.rank >= 0 ? parent.rank + 1 : ""
                                color: theme.onAccent
                                font.pixelSize: 12
                                font.weight: Font.DemiBold
                            }
                        }
                        Label {
                            Layout.fillWidth: true
                            text: savedRow.modelData.name
                            color: savedRow.deleted ? theme.muted : theme.text
                            font.strikeout: savedRow.deleted
                            font.pixelSize: 15
                            elide: Text.ElideRight
                        }
                        // Colonne de largeur fixe : la durée ou, ligne barrée,
                        // « Annuler » ; le nom ne bouge pas de l'une à l'autre
                        Item {
                            Layout.preferredWidth: 64
                            Layout.fillHeight: true
                            // Durée : étiquette, comme sur les blocs de la séance
                            Rectangle {
                                visible: !savedRow.deleted
                                anchors.right: parent.right
                                anchors.verticalCenter: parent.verticalCenter
                                width: savedTagLabel.implicitWidth + 12
                                height: 20
                                radius: 10
                                color: Qt.alpha(theme.text, 0.09)
                                Label {
                                    id: savedTagLabel
                                    anchors.centerIn: parent
                                    text: win.blocksDurationText([savedRow.modelData])
                                    color: theme.muted
                                    font.pixelSize: 12
                                    font.weight: Font.DemiBold
                                    font.features: { "tnum": 1 }
                                }
                            }
                            Label {
                                visible: savedRow.deleted
                                anchors.right: parent.right
                                anchors.rightMargin: 6
                                anchors.verticalCenter: parent.verticalCenter
                                text: "Annuler"
                                color: theme.text
                                font.pixelSize: 13
                                font.weight: Font.DemiBold
                                font.underline: undoMouse.containsMouse
                                MouseArea {
                                    id: undoMouse
                                    anchors.fill: parent
                                    anchors.margins: -10
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: addDialog.undo(savedRow.modelData.name)
                                }
                            }
                        }
                        FlatButton {
                            // Place réservée : la ligne ne bouge pas au survol
                            enabled: !savedRow.deleted
                            opacity: rowHover.hovered && !savedRow.deleted ? 1 : 0
                            ghost: true
                            implicitHeight: 28
                            implicitWidth: 24
                            leftPadding: 0
                            rightPadding: 0
                            // Corbeille
                            Shape {
                                anchors.centerIn: parent
                                width: 16; height: 18
                                preferredRendererType: Shape.CurveRenderer
                                ShapePath {
                                    strokeColor: theme.muted
                                    strokeWidth: 1.6; fillColor: "transparent"
                                    joinStyle: ShapePath.RoundJoin
                                    capStyle: ShapePath.RoundCap
                                    // Couvercle et poignée
                                    startX: 1; startY: 4
                                    PathLine { x: 15; y: 4 }
                                    PathMove { x: 5.5; y: 4 }
                                    PathLine { x: 5.5; y: 1.5 }
                                    PathLine { x: 10.5; y: 1.5 }
                                    PathLine { x: 10.5; y: 4 }
                                    // Cuve
                                    PathMove { x: 3; y: 4 }
                                    PathLine { x: 4; y: 16.5 }
                                    PathLine { x: 12; y: 16.5 }
                                    PathLine { x: 13; y: 4 }
                                }
                            }
                            Tip {
                                visible: parent.hovered
                                delay: 600
                                text: "Supprimer de mes blocs"
                            }
                            onClicked: addDialog.remove(savedRow.modelData.name)
                        }
                    }
                }
            }

            RowLayout {
                Layout.fillWidth: true
                Layout.topMargin: 6
                FlatButton {
                    text: "Créer un bloc"
                    onClicked: { addDialog.close(); blockEditor.openNew() }
                }
                Item { Layout.fillWidth: true }
                FlatButton { text: "Fermer"; onClicked: addDialog.close() }
                FlatButton {
                    text: addDialog.picked.length > 1 ? "Ajouter les " + addDialog.picked.length + " blocs"
                                                     : "Ajouter le bloc"
                    primary: true
                    enabled: addDialog.picked.length > 0
                    onClicked: { win.addSavedBlocks(addDialog.picked); addDialog.close() }
                }
            }
        }
    }

    // ---- Couleurs des types ---------------------------------
    // Une palette propose des couleurs qui vont bien ensemble ; on choisit
    // laquelle va à chaque type (une couleur déjà prise est échangée).
    readonly property var colorSettings: ({ prep: "colorPrep", work: "colorWork",
                                            rest: "colorRest" })
    // Toutes dans le même ordre de teintes : rouge, jaune, vert, turquoise,
    // bleu, violet. "start" : la place que chaque type prend d'emblée.
    readonly property var palettes: [
        { name: "Vive", start: [1, 0, 4],
          colors: ["#ef4444", "#eab308", "#22c55e", "#14b8a6", "#3b82f6", "#a855f7"] },
        { name: "Douce", start: [1, 0, 4],
          colors: ["#fca5a5", "#fcd34d", "#86efac", "#5eead4", "#93c5fd", "#c4b5fd"] },
        { name: "Profonde", start: [1, 0, 4],
          colors: ["#b91c1c", "#a16207", "#15803d", "#0f766e", "#1d4ed8", "#7e22ce"] }
    ]
    // Celle choisie ; sinon celle qui contient les couleurs en cours
    readonly property var currentPalette: palettes.find(p => p.name === settings.palette)
        || palettes.find(p => types.every(t => p.colors.indexOf(usedColor(t.key)) >= 0))
        || palettes[0]

    function customColor(k) { return settings[colorSettings[k]] }
    function usedColor(k) { return (customColor(k) || theme.defaults[k]).toLowerCase() }
    function setTypeColor(k, c) { settings[colorSettings[k]] = c }
    function assignColor(k, c) {
        const previous = usedColor(k)
        const other = types.find(t => t.key !== k && usedColor(t.key) === c)
        setTypeColor(k, c)
        if (other)
            setTypeColor(other.key, previous)
    }
    // Change de palette en gardant l'association (mêmes places dans la
    // nouvelle), si les quatre couleurs en cours viennent de l'actuelle.
    function choosePalette(next) {
        const places = types.map(t => currentPalette.colors.indexOf(usedColor(t.key)))
        const keep = places.every((n, i) => n >= 0 && places.indexOf(n) === i)
        const colors = types.map((t, i) => next.colors[keep ? places[i] : next.start[i]])
        types.forEach((t, i) => setTypeColor(t.key, colors[i]))
        settings.palette = next.name
    }

    // Pastille à cliquer, entourée si c'est la couleur en cours
    component Swatch: Rectangle {
        id: sw
        property bool selected: false
        signal clicked()
        width: 24; height: 24; radius: 12
        border.width: selected ? 2.5 : swMouse.containsMouse ? 1.5 : 0
        border.color: theme.text
        MouseArea {
            id: swMouse
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: sw.clicked()
        }
    }

    ModalPopup {
        id: settingsDialog
        objectName: "settingsDialog"

        contentItem: ColumnLayout {
            spacing: 14

            Label {
                text: "Couleurs"
                color: theme.text
                font.pixelSize: 17
                font.weight: Font.DemiBold
            }

            GridLayout {
                Layout.fillWidth: true
                columns: 3
                columnSpacing: 8
                rowSpacing: 8
                uniformCellWidths: true
                Repeater {
                    model: win.palettes
                    delegate: Rectangle {
                        id: pal
                        required property var modelData
                        readonly property bool selected: win.currentPalette.name === modelData.name
                        objectName: "palette_" + modelData.name
                        Layout.fillWidth: true
                        implicitHeight: 40
                        radius: 8
                        color: palMouse.containsMouse ? theme.track : theme.line
                        border.width: selected ? 2 : 0
                        border.color: theme.text
                        Row {
                            anchors.centerIn: parent
                            spacing: 4
                            Repeater {
                                model: pal.modelData.colors
                                delegate: Rectangle {
                                    required property string modelData
                                    width: 14; height: 14; radius: 7
                                    color: modelData
                                }
                            }
                        }
                        MouseArea {
                            id: palMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: win.choosePalette(pal.modelData)
                        }
                    }
                }
            }

            Repeater {
                model: win.types
                delegate: RowLayout {
                    id: typeRow
                    required property var modelData
                    readonly property string key: modelData.key
                    readonly property string used: win.usedColor(key)
                    Layout.fillWidth: true
                    spacing: 8

                    Label {
                        Layout.fillWidth: true
                        text: typeRow.modelData.name
                        color: theme.text
                        font.pixelSize: 15
                    }
                    Repeater {
                        model: win.currentPalette.colors
                        delegate: Swatch {
                            required property string modelData
                            color: modelData
                            selected: typeRow.used === modelData
                            onClicked: win.assignColor(typeRow.key, modelData)
                        }
                    }
                }
            }

            RowLayout {
                Layout.fillWidth: true
                Layout.topMargin: 6
                Item { Layout.fillWidth: true }
                FlatButton { text: "Fermer"; primary: true; onClicked: settingsDialog.close() }
            }
        }
    }
}
