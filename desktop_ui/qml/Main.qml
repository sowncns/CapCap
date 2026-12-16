import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import QtQuick.Dialogs as Files
import CapCap

ApplicationWindow {
    id: app
    visible: true
    width: Math.min(1440, Screen.desktopAvailableWidth)
    height: Math.min(900, Screen.desktopAvailableHeight - 40)
    minimumWidth: 1040
    minimumHeight: 600
    property var store: typeof projectStore === "undefined" ? null : projectStore
    property var project: null
    property bool home: store !== null
    title: "CapCap Studio" + (home || !project ? "" : " — " + project.name)
    color: Theme.window
    font.family: "Segoe UI"
    font.pixelSize: 13
    palette.windowText: Theme.text
    palette.text: Theme.text
    palette.placeholderText: Theme.muted
    palette.buttonText: Theme.text
    palette.window: Theme.panel
    palette.button: Theme.panelRaised
    palette.base: Theme.window
    // Qt Basic uses Light for hovered menu rows and Mid for open combo boxes.
    palette.light: Theme.accentSoft
    palette.midlight: "#345488"
    palette.mid: Theme.border
    palette.brightText: "white"
    palette.highlight: Theme.accent
    palette.highlightedText: "white"
    property int tool: 0
    property alias playerView: previewPlayer
    property alias layers: layerList
    ListModel { id: layerList }
    property int chosen: -1
    property var savedLayers: []
    property var workspace: ({})
    readonly property var catalog: store?.catalog || {}
    readonly property var voiceIds: Object.keys(catalog).length ? Object.keys(catalog) : (store?.voices ? store.voices() : [])
    readonly property var voiceLabels: voiceIds.map(id=>catalog[id] || id)
    property alias memory: subtitleMemory
    SubtitleMemory { id: subtitleMemory; host: ApplicationWindow.window }
    property alias jobs: jobsDialog
    property alias pipeline: workflow
    Pipeline { id: workflow; jobs: jobsDialog }
    Jobs { id: jobsDialog; host: ApplicationWindow.window; flow: workflow }
    function openLog() { logDialog.open() }
    Dialog {
        id: logDialog
        anchors.centerIn: parent
        modal: true
        width: Math.min(800, app.width - 60)
        height: Math.min(500, app.height - 80)
        contentItem: LogBox { jobs: jobsDialog }
        standardButtons: Dialog.Close
    }
    function openContext() {
        previewPlayer.pause()
        contextEditor.open()
    }
    ContextEditor { id: contextEditor; app: ApplicationWindow.window }
    readonly property var currentLayer: chosen >= 0 && chosen < layerList.count ? layerList.get(chosen) : null
    readonly property bool typing: activeFocusItem instanceof TextInput || activeFocusItem instanceof TextEdit
    readonly property var kinds: ["Phụ đề", "Làm mờ", "Mặt nạ", "Logo", "Văn bản"]
    // Match app.layers.follow_subtitles.merge_subtitle_windows in milliseconds.
    readonly property var subtitleWindows: {
        const duration = previewPlayer.duration
        const spans = []
        for (const r of savedLayers.filter(r => r.kind === 0 && r.shown && r.caption?.trim() && r.finish > r.begin)
                 .sort((a,b) => a.begin-b.begin)) {
            const start = Math.max(0, r.begin-50)
            const end = Math.min(duration, r.finish+50)
            if (end <= start) continue
            const last = spans[spans.length-1]
            if (last && start-last.finish <= 350) last.finish = Math.max(last.finish,end)
            else spans.push({begin:start,finish:end})
        }
        return spans.filter(s => s.finish-s.begin >= 120)
    }
    function setSubtitleCover(enabled) {
        if (!currentLayer || currentLayer.locked || ![1,2].includes(currentLayer.kind)) return
        if (enabled && !subtitleWindows.length) return
        change("coverSubtitles",enabled)
        if (enabled) previewPlayer.seek(subtitleWindows[0].begin)
        else if (currentLayer) previewPlayer.seek(currentLayer.begin)
    }
    function defaults(row) {
        return Object.assign({bold:true,outline:true,backdrop:false,pixelate:false,follow:false,coverSubtitles:false,original:"",
            memoryKey:"",sourceType:"",speaker:"",locked:false,originalBegin:row.begin,originalEnd:row.finish},row)
    }
    function restoreLayers(rows) {
        chosen = -1
        layerList.clear()
        for (const row of rows) layerList.append(defaults(row))
    }
    onProjectChanged: {
        jobsDialog.historyText = ""
        undoLayers = []
        redoLayers = []
        workspace = project?.workspace || {}
        jobsDialog.styleText = workspace.translationStyle || ""
        jobsDialog.stylePreset = workspace.translationPreset || "general_default"
        savedLayers = project?.layers || []
        restoreLayers(savedLayers)
    }
    property var undoLayers: []
    property var redoLayers: []
    function rememberLayers(edit = null) {
        undoLayers = undoLayers.slice(-29).concat([{rows:savedLayers,edit:edit}])
        redoLayers = []
    }
    function commitLayers(rows) {
        if (store && !store.saveLayers(rows)) return false
        rememberLayers()
        savedLayers = rows
        restoreLayers(rows)
        return true
    }
    function history(back) {
        const stack = back ? undoLayers : redoLayers
        if (!stack.length) return
        const entry = stack[stack.length-1]
        const rows = entry.rows
        if (store && !store.saveLayers(rows)) return
        memory.applyHistory(entry.edit,back)
        if (back) {
            redoLayers = redoLayers.concat([{rows:savedLayers,edit:entry.edit}])
            undoLayers = stack.slice(0,-1)
        } else {
            undoLayers = undoLayers.concat([{rows:savedLayers,edit:entry.edit}])
            redoLayers = stack.slice(0,-1)
        }
        savedLayers = rows
        restoreLayers(rows)
    }
    function bulk(action, find, replacement, delta) {
        const rows = savedLayers.map(r=>defaults(r))
        const selected = rows[chosen]
        let changed = false
        const duration = previewPlayer.duration
        for (let r of rows) {
            if (r.kind!==0 || r.locked || (find && !r.caption.includes(find))) continue
            if (action==="replace" && find) {
                r.original = r.original || r.caption
                r.caption = r.caption.split(find).join(replacement)
            } else if (action==="shift" && delta) {
                const offset = Math.max(-r.begin,Math.min(duration-r.finish,delta))
                r.begin += offset
                r.finish += offset
            } else if (action==="style" && selected?.kind===0) {
                for (const key of ["px","py","pw","ph","bold","outline","backdrop","size","tint"]) r[key]=selected[key]
            } else if (action==="speaker" && selected?.kind===0) r.speaker=selected.speaker
            else if (action==="restore" && r.original) r.caption=r.original
            else continue
            changed = true
        }
        if (changed) commitLayers(rows)
    }
    function editDialogue(split, cursor) {
        const rows = savedLayers.map(r=>defaults(r))
        const r = rows[chosen]
        if (!r || r.kind!==0 || r.locked) return
        r.memoryKey = ""
        r.sourceType = "edited"
        if (split) {
            const cut = previewPlayer.position
            if (cut<=r.begin || cut>=r.finish || cursor<=0 || cursor>=r.caption.length) return
            const at = Math.round(r.original.length*cursor/r.caption.length)
            const right = Object.assign({},r,{begin:cut,originalBegin:cut,originalEnd:r.finish,
                caption:r.caption.slice(cursor).trim(),original:r.original.slice(at)})
            r.caption = r.caption.slice(0,cursor).trim()
            if (!right.caption || !r.caption) return
            r.original = r.original.slice(0,at)
            r.originalBegin=r.begin
            r.originalEnd=r.finish=cut
            rows.splice(chosen+1,0,right)
        } else {
            const next = rows.filter(c=>c.kind===0 && c.begin>r.begin).sort((a,b)=>a.begin-b.begin)[0]
            if (!next || next.locked) return
            r.original = (r.original||r.caption)+" "+(next.original||next.caption)
            r.caption += " "+next.caption
            r.originalEnd=r.finish=Math.max(r.finish,next.finish)
            rows.splice(rows.indexOf(next),1)
        }
        commitLayers(rows)
    }
    function persist(edit = null) {
        const rows = []
        for (let i=0; i<layerList.count; ++i)
            rows.push(JSON.parse(JSON.stringify(layerList.get(i))))
        if (store && !store.saveLayers(rows)) restoreLayers(savedLayers)
        else {
            if (edit && !memory.write([edit])) edit = null
            rememberLayers(edit)
            savedLayers = rows
            if (edit) jobsDialog.logLine(edit.after ? "Đã ghi nhớ câu vừa sửa" : "Đã bỏ ghi nhớ câu này")
            return true
        }
        return false
    }
    function choose(i, jump) {
        previewPlayer.pause()
        chosen = i
        selectTool(layerList.get(i).kind === 0 ? 4 : 5)
        showProps = true
        if (jump) previewPlayer.seek(currentLayer.coverSubtitles && subtitleWindows.length
            ? subtitleWindows[0].begin : currentLayer.begin)
    }
    function addLayer(kind, path) {
        if (!previewPlayer.duration) return
        const begin = Math.min(previewPlayer.position, previewPlayer.duration-1)
        const logo = kind === 3
        layerList.append(defaults({kind:kind, begin:begin, finish:kind === 0 ? Math.min(begin+3000,previewPlayer.duration) : previewPlayer.duration,
            px:logo ? 0.75 : 0.15, py:logo ? 0.05 : 0.75, pw:logo ? 0.20 : 0.70, ph:0.15,
            caption:kind === 0 ? "Phụ đề mới" : kind===4 ? "Văn bản" : "", asset:path || "", strength:kind === 1 ? 75 : 100,
            tint:kind === 2 ? "#000000" : "#ffffff", size:5, shown:true}))
        choose(layerList.count-1,true)
        persist()
    }
    function change(key, value) {
        if (!currentLayer) return
        layerList.setProperty(chosen,key,value)
        persist()
    }
    property bool showTools: true
    property bool showProps: true
    property bool focusView: false
    readonly property var names: ["Tư liệu", "Nhận dạng", "Dịch", "Giọng đọc", "Phụ đề", "Hiệu ứng"]
    function selectTool(i) {
        if (home) return
        tool = i
        showTools = true
        focusView = false
    }
    Shortcut { sequence: "F11"; onActivated: app.focusView = !app.focusView }
    Shortcut { sequence: "Escape"; onActivated: app.focusView = false }
    Shortcut { sequence: "Ctrl+["; onActivated: { app.focusView = false; app.showTools = !app.showTools } }
    Shortcut { sequence: "Ctrl+]"; onActivated: { app.focusView = false; app.showProps = !app.showProps } }
    ProjectBar {
        id: bar
        visible: !app.home
        width: parent.width
        controls: app
    }
    component Grip: Rectangle {
        implicitWidth: 5
        implicitHeight: 5
        color: SplitHandle.hovered || SplitHandle.pressed ? Theme.accent : "#111317"
    }
    SplitView {
        visible: !app.home
        anchors.fill: parent
        anchors.topMargin: bar.height
        orientation: Qt.Vertical
        handle: Grip {
            implicitHeight: 10
            Rectangle {
                anchors.centerIn: parent
                width: 72; height: 4; radius: 2
                color: Theme.muted
            }
        }
        SplitView {
            SplitView.fillHeight: true
            SplitView.minimumHeight: 216
            handle: Grip {}
            Inspector {
                objectName: "toolsPane"
                visible: app.showTools && !app.focusView
                controls: app
                SplitView.minimumWidth: 214
                SplitView.preferredWidth: Math.round(app.width * 0.2)
                SplitView.maximumWidth: Math.floor(app.width * 0.31)
            }
            PreviewCanvas {
                id: previewPlayer
                SplitView.fillWidth: true
                SplitView.minimumWidth: 380
                controls: app
            }
            Inspector {
                visible: app.showProps && !app.focusView
                controls: app
                propertiesMode: true
                SplitView.minimumWidth: 214
                SplitView.preferredWidth: Math.round(app.width * 0.21)
                SplitView.maximumWidth: Math.floor(app.width * 0.31)
            }
        }
        Timeline {
            viewer: previewPlayer
            objectName: "tracksPane"
            visible: !app.focusView
            SplitView.minimumHeight: 176
            SplitView.preferredHeight: Math.round(app.height * 0.32)
            SplitView.maximumHeight: app.height - bar.height - 226
        }
    }
    function saveCopy() {
        if (!project || home || workflow.visible || jobsDialog.visible) return
        previewPlayer.pause()
        copyName.text = project.name + " - Bản sao"
        copyBox.open()
        copyName.forceActiveFocus()
        copyName.selectAll()
    }
    Shortcut { sequence: "Ctrl+Shift+S"; onActivated: app.saveCopy() }
    Shortcut { sequence: "Ctrl+O"; enabled: !jobsDialog.visible && !workflow.visible; onActivated: { picker.mode = 0; picker.open() } }
    Files.FileDialog {
        id: picker
        onVisibleChanged: if (visible) previewPlayer.pause()
        title: "Mở dự án hoặc nhập video"
        property int mode: 0
        nameFilters: mode === 1 ? ["Dự án Studio (*.ccstudio)", "Nhập bản sao CapCap (project.json)"] : mode === 2 ? ["Video (*.mp4 *.mov *.mkv *.avi *.webm *.m4v)"] : ["Video và dự án (*.mp4 *.mov *.mkv *.avi *.webm *.m4v *.ccstudio project.json)"]
        onAccepted: app.store.open(selectedFile)
    }
    ProjectHome {
        anchors.fill: parent
        visible: app.home
        controls: app
        onBrowse: projectOnly => { picker.mode = projectOnly ? 1 : 2; picker.open() }
    }
    Connections {
        target: app.store
        function onOpened(data) {
            app.project = data
            app.home = false
            app.selectTool(0)
            app.showProps = true
        }
        function onFailed(message) { errorText.text = message; errorBox.open() }
    }
    Dialog {
        id: copyBox
        anchors.centerIn: parent
        modal: true
        title: "Lưu bản sao"
        width: 410
        ColumnLayout {
            width: parent.width
            TextField { id: copyName; Layout.fillWidth: true; maximumLength: 180; placeholderText: "Tên dự án" }
            RowLayout {
                Layout.alignment: Qt.AlignRight
                Button { text: "Hủy"; onClicked: copyBox.close() }
                Button { text: "Lưu"; highlighted: true; enabled: !!copyName.text.trim(); onClicked: copyBox.accept() }
            }
        }
        onAccepted: app.store.copy(copyName.text)
    }
    Dialog {
        id: errorBox
        modal: true
        anchors.centerIn: parent
        title: "CapCap Studio"
        standardButtons: Dialog.Ok
        Label { id: errorText; width: 360; wrapMode: Text.Wrap }
    }
    Popup {
        anchors.centerIn: parent
        modal: true
        closePolicy: Popup.NoAutoClose
        visible: app.store ? app.store.busy : false
        RowLayout {
            BusyIndicator { running: parent.visible }
            Label { text: "Đang đọc video…" }
        }
    }
}

