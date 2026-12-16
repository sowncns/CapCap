import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import CapCap

Rectangle {
    id: timeline
    required property var viewer
    color: Theme.panel
    readonly property var app: viewer.controls
    property bool layerFocus: false
    readonly property bool subtitleSelected: layerFocus && app.currentLayer?.kind === 0
    function editCaption(i) {
        const row = app.layers.get(i)
        if (!row || row.kind !== 0 || row.locked) return
        app.choose(i, true)
        layerFocus = true
        editor.rowIndex = i
        editor.translation = row.sourceType === "translation"
        editor.key = row.memoryKey || (!row.sourceType && !row.original && row.caption.trim()
            ? "OCR " + app.jobs.codes[app.jobs.sourceIndex] + ":" + row.caption.trim() : "")
        learn.checked = !!row.memoryKey && editor.allowed
        input.text = row.caption
        editor.x = Math.max(6, Math.min(width-editor.width-6, lane.x + row.begin*scaleMs-lane.contentX))
        editor.y = 60 + trackHeight - editor.height - 4
        editor.open()
        input.forceActiveFocus()
        input.selectAll()
    }
    Popup {
        id: editor
        property string key: ""
        property bool translation: false
        readonly property bool allowed: !!key && (translation ? timeline.app.memory.translationEnabled : timeline.app.memory.ocrEnabled)
        property int rowIndex: -1
        width: Math.min(460, timeline.width-12)
        padding: 10
        modal: true
        focus: true
        closePolicy: Popup.CloseOnEscape
        background: Rectangle { radius: 8; color: Theme.panel; border.color: "#b599ff" }
        function save() {
            const row = timeline.app.layers.get(rowIndex)
            if (!row || row.locked || !input.text.trim()) return
            if (input.text !== row.caption) {
                const edit = allowed && learn.checked ? timeline.app.memory.change(key,input.text) : null
                timeline.app.layers.setProperty(rowIndex, "caption", input.text)
                if (allowed && learn.checked && !row.memoryKey)
                    timeline.app.layers.set(rowIndex,{memoryKey:key,sourceType:"ocr"})
                if (!timeline.app.persist(edit)) { close(); return }
            }
            close()
        }
        contentItem: ColumnLayout {
            TextArea {
                id: input
                objectName: "timelineCaption"
                Layout.fillWidth: true
                Layout.preferredHeight: 74
                wrapMode: TextEdit.Wrap
                selectByMouse: true
                Keys.onPressed: event => {
                    if ((event.key === Qt.Key_Return || event.key === Qt.Key_Enter) && !(event.modifiers & Qt.ShiftModifier)) {
                        event.accepted = true
                        editor.save()
                    }
                }
            }
            CheckBox {
                id: learn
                objectName: "rememberCaption"
                visible: editor.allowed
                text: editor.translation ? "Ghi nhớ bản dịch đã sửa" : "Ghi nhớ cho OCR"
            }
            RowLayout {
                Label { text: "Shift+Enter xuống dòng"; color: Theme.muted; Layout.fillWidth: true }
                Button { text: "Hủy"; onClicked: editor.close() }
                Button { text: "Lưu  ↵"; highlighted: true; enabled: !!input.text.trim(); onClicked: editor.save() }
            }
        }
    }
    function undo(back) {
        if (layerFocus) app.history(back)
        else commit(back ? -1 : -2,0,0,0)
    }
    function removeSelected() {
        if (!layerFocus) { commit(2,selected,0,selected); return }
        const i = app.chosen
        if (!subtitleSelected || app.currentLayer.locked) return
        app.chosen = -1
        app.layers.remove(i)
        app.persist()
    }
    readonly property bool canDelete: editable && (layerFocus ? subtitleSelected && !app.currentLayer.locked : rows.length>1)
    readonly property bool canUndo: editable && (layerFocus ? app.undoLayers.length : past.length) > 0
    readonly property bool canRedo: editable && (layerFocus ? app.redoLayers.length : future.length) > 0
    property int selected: 0
    property real zoom: 1
    property var past: []
    property var future: []
    readonly property var rows: viewer.clips
    readonly property bool editable: visible && !editor.visible && !viewer.controls.typing && viewer.seekable && !!viewer.controls.store
        && !viewer.controls.store.busy && !viewer.controls.home
    readonly property real scaleMs: lane.contentWidth / Math.max(1,viewer.duration)
    readonly property int cursorIndex: viewer.locate(viewer.position)
    readonly property var cursorClip: rows[cursorIndex]
    readonly property bool canSplit: editable && rows.length < 4096 && !!cursorClip
        && viewer.position > cursorClip.offset && viewer.position < cursorClip.offset + cursorClip.end - cursorClip.start
    readonly property bool canJoin: editable && selected+1 < rows.length && rows[selected].end === rows[selected+1].start
    Connections {
        target: timeline.viewer.controls
        function onToolChanged() {
            if (timeline.app.tool !== 4) timeline.layerFocus = false
        }
        function onProjectChanged() {
            editor.close()
            timeline.layerFocus = false
            timeline.past = []
            timeline.future = []
            timeline.selected = 0
            timeline.zoom = 1
            lane.contentX = 0
        }
    }
    function commit(op, index, value, dest) {
        if (!editable) return
        layerFocus = false
        viewer.pause()
        const old = {rows:rows, selected:selected, time:viewer.position}
        const history = op === -1 ? past : future
        const state = op < 0 ? history[history.length-1] : null
        const result = viewer.controls.store.edit(state ? state.rows : rows, viewer.sourceLength,
            Math.max(0,op), state ? 0 : index, Math.round(value))
        if (!result.length) return
        past = op === -1 ? past.slice(0,-1) : past.slice(-49).concat([old])
        future = op === -1 ? future.concat([old]) : op === -2 ? future.slice(0,-1) : []
        viewer.edits = result
        selected = Math.min(result.length-1, state ? state.selected : dest)
        viewer.seek(state ? state.time : rows[selected].offset)
    }
    function split() {
        if (canSplit) commit(1,cursorIndex,cursorClip.start + viewer.position - cursorClip.offset,cursorIndex+1)
    }
    function changeZoom(factor, anchor = viewer.position * scaleMs - lane.contentX) {
        const time = (lane.contentX + anchor) / scaleMs
        zoom = Math.min(128, Math.max(1, zoom * factor))
        lane.contentX = Math.max(0,Math.min(lane.contentWidth-lane.width,time*scaleMs-anchor))
    }
    Shortcut { sequence: "Ctrl+B"; enabled: timeline.canSplit; onActivated: timeline.split() }
    Shortcut { sequence: "Delete"; enabled: timeline.canDelete; onActivated: timeline.removeSelected() }
    Shortcut { sequence: "Ctrl+Z"; enabled: timeline.canUndo; onActivated: timeline.undo(true) }
    Shortcut { sequence: "Ctrl+Y"; enabled: timeline.canRedo; onActivated: timeline.undo(false) }
    component Tool: Button {
        flat: true
        focusPolicy: Qt.NoFocus
        implicitHeight: 28
        implicitWidth: Math.max(30, contentItem.implicitWidth + 22)
        background: Rectangle {
            radius: 6
            color: parent.down ? Theme.accentSoft : parent.hovered ? Theme.border : Theme.panelRaised
            opacity: parent.enabled ? 1 : 0.45
        }
    }
    RowLayout {
        width: parent.width; height: 36; spacing: 5
        Label { Layout.leftMargin: 12; text: "Dòng thời gian"; font.bold: true; color: Theme.text; Layout.preferredWidth: 138 }
        Tool { text: "Hoàn tác"; enabled: timeline.canUndo; onClicked: timeline.undo(true) }
        Tool { text: "Làm lại"; enabled: timeline.canRedo; onClicked: timeline.undo(false) }
        Tool { visible: timeline.subtitleSelected; text: "Sửa câu"; enabled: !timeline.app.currentLayer?.locked; onClicked: timeline.editCaption(timeline.app.chosen) }
        Tool { visible: !timeline.subtitleSelected; text: "Cắt"; enabled: timeline.canSplit; onClicked: timeline.split() }
        Tool { visible: !timeline.subtitleSelected; text: "Nối"; enabled: timeline.canJoin; onClicked: timeline.commit(6,timeline.selected,0,timeline.selected) }
        Tool { text: "Xóa"; enabled: timeline.canDelete; onClicked: timeline.removeSelected() }
        Item { Layout.fillWidth: true }
        Label { visible: timeline.width >= 1220; text: timeline.rows.length + " đoạn   ·   " + timeline.viewer.clock(timeline.viewer.duration); color: Theme.muted }
        Tool { text: "−"; enabled: timeline.zoom>1; onClicked: timeline.changeZoom(0.5) }
        Slider {
            id: zoomSlider
            objectName: "timelineZoom"
            Accessible.name: "Thu phóng dòng thời gian"
            Layout.preferredWidth: 115
            Layout.preferredHeight: 28
            from: 0; to: 7; stepSize: 1
            snapMode: Slider.SnapAlways
            focusPolicy: Qt.NoFocus
            value: Math.log2(timeline.zoom)
            onMoved: timeline.changeZoom(Math.pow(2,value) / timeline.zoom)
            background: Rectangle {
                x: zoomSlider.leftPadding; y: (zoomSlider.height-4)/2
                width: zoomSlider.availableWidth; height: 4; radius: 2; color: Theme.border
                Rectangle { width: parent.width*zoomSlider.visualPosition; height: 4; color: Theme.accent; radius: 2 }
            }
            handle: Rectangle {
                width: 13; height: 13; radius: 7
                x: zoomSlider.leftPadding + (zoomSlider.availableWidth-width)*zoomSlider.visualPosition
                y: (zoomSlider.height-height)/2
                color: zoomSlider.pressed ? Theme.accent : "#cbe2ff"
            }
        }
        Label { Layout.preferredWidth: 34; text: timeline.zoom + "×"; color: Theme.text }
        Tool { text: "+"; enabled: timeline.zoom<128; onClicked: timeline.changeZoom(2) }
        Tool { text: "Vừa khung"; onClicked: timeline.changeZoom(0) }
    }
    readonly property real trackHeight: (height-72)/4
    Column {
        y: 60
        Repeater {
            model: ["Video", "Phụ đề", "Hiệu ứng", "Âm thanh"]
            Rectangle {
                width: timeline.width; height: timeline.trackHeight
                color: index%2 ? "#191c21" : "#21252b"
                Rectangle {
                    x: 12; anchors.verticalCenter: parent.verticalCenter
                    width: 28; height: Math.min(21, parent.height-4); radius: 5
                    color: ["#254574","#543977","#704526","#175345"][index]
                    Label { anchors.centerIn: parent; font.bold: true; font.pixelSize: 11; text: ["V1","S1","FX","A1"][index] }
                }
                Label { x: 50; anchors.verticalCenter: parent.verticalCenter; text: modelData; color: Theme.text }
            }
        }
    }
    Flickable {
        id: lane
        x: 155; y: 36; width: parent.width-x; height: parent.height-y
        clip: true; contentWidth: width*timeline.zoom; contentHeight: height
        boundsBehavior: Flickable.StopAtBounds
        interactive: false
        WheelHandler {
            target: null
            onWheel: event => {
                if (event.modifiers & Qt.ControlModifier)
                    timeline.changeZoom(event.angleDelta.y > 0 ? 2 : 0.5, event.x)
                else lane.contentX = Math.max(0, Math.min(lane.contentWidth-lane.width,
                    lane.contentX - (event.angleDelta.x || event.angleDelta.y)))
            }
        }
        MouseArea {
            anchors.fill: parent
            acceptedButtons: Qt.MiddleButton
            property real origin
            onPressed: mouse => origin = mouse.x
            onPositionChanged: mouse => {
                if (pressed) lane.contentX = Math.max(0, Math.min(lane.contentWidth-lane.width, lane.contentX + origin - mouse.x))
            }
        }
        ScrollBar.horizontal: ScrollBar { policy: ScrollBar.AlwaysOn; interactive: true }
        Row {
            Repeater {
                model: 10*timeline.zoom
                delegate: Item {
                    width: lane.width/10; height: 24
                    Label { x: 4; text: timeline.viewer.clock(index*timeline.viewer.duration/(10*timeline.zoom)); color: Theme.muted; font.family: "Consolas"; font.pixelSize: 11 }
                    Rectangle { anchors.bottom: parent.bottom; width: 1; height: 7; color: Theme.muted }
                }
            }
        }
        MouseArea {
            width: lane.contentWidth; height: 24
            onPressed: mouse => timeline.viewer.seek(mouse.x/timeline.scaleMs)
            onPositionChanged: mouse => { if (pressed) timeline.viewer.seek(mouse.x/timeline.scaleMs) }
        }
        Repeater {
            model: timeline.rows
            delegate: Item {
                id: pair
                x: modelData.offset*timeline.scaleMs
                width: Math.max(1,(modelData.end-modelData.start)*timeline.scaleMs)
                height: lane.height
                property int number: index
                property var segment: modelData
                Repeater {
                    model: 2
                    delegate: Rectangle {
                        y: 25 + index*3*timeline.trackHeight
                        height: timeline.trackHeight-2
                        width: Math.max(1,pair.width-1)
                        radius: 3
                        clip: true
                        color: index ? "#175348" : "#254a80"
                        Rectangle {
                            x: 3; y: 3; radius: 1; width: 3; height: parent.height-6
                            color: index ? "#52dcc4" : "#7cb9ff"
                        }
                        border.color: !timeline.layerFocus && pair.number === timeline.selected ? "#c4defe" : "transparent"
                        Label {
                            x: 9; anchors.verticalCenter: parent.verticalCenter
                            text: (index ? "A" : "V") + (pair.number+1) + "   " + ((pair.segment.end-pair.segment.start)/1000).toFixed(2) + " s"
                            color: Theme.text
                        }
                        MouseArea {
                            id: drag
                            anchors.fill: parent
                            enabled: timeline.editable
                            hoverEnabled: true
                            property real origin
                            property int action
                            function mode(px) {
                                const edge = Math.min(8,width/4)
                                return px < edge ? 4 : px > width-edge ? 5 : 3
                            }
                            cursorShape: mode(mouseX) === 3 ? Qt.OpenHandCursor : Qt.SizeHorCursor
                            onPressed: mouse => {
                                timeline.viewer.pause()
                                timeline.layerFocus = false
                                timeline.selected = pair.number
                                origin = mouse.x
                                action = mode(mouse.x)
                            }
                            onReleased: mouse => {
                                const delta = Math.round((mouse.x-origin)/timeline.scaleMs)
                                const time = Math.max(0,Math.min(timeline.viewer.duration,(pair.x+mouse.x)/timeline.scaleMs))
                                const i = pair.number
                                if (Math.abs(mouse.x-origin)<3) timeline.viewer.seek(time)
                                else if (action === 3) {
                                    const dest = timeline.viewer.locate(time)
                                    if (dest !== i) timeline.commit(3,i,dest,dest)
                                } else if (action === 4 && delta)
                                    timeline.commit(4,i,Math.max(0,pair.segment.start+timeline.viewer.duration-timeline.viewer.sourceLength,Math.min(pair.segment.end-1,pair.segment.start+delta)),i)
                                else if (action === 5 && delta)
                                    timeline.commit(5,i,Math.min(timeline.viewer.sourceLength,pair.segment.end+timeline.viewer.sourceLength-timeline.viewer.duration,Math.max(pair.segment.start+1,pair.segment.end+delta)),i)
                            }
                            Rectangle { visible: drag.pressed; x: drag.mouseX; width: 2; height: parent.height; color: "white" }
                        }
                    }
                }
            }
        }
        Repeater {
            model: timeline.viewer.controls.layers
            delegate: Rectangle {
                id: cue
                readonly property bool active: timeline.app.chosen === index
                readonly property bool movable: kind === 0 && !locked && timeline.viewer.duration > 0
                readonly property int leftTime: begin + (handle.mode === 2 ? 0 : handle.delta)
                readonly property int rightTime: finish + (handle.mode === 1 ? 0 : handle.delta)
                x: leftTime * timeline.scaleMs
                width: Math.max(1,(rightTime-leftTime)*timeline.scaleMs)
                y: 25 + (kind === 0 ? 1 : 2)*timeline.trackHeight
                height: timeline.trackHeight-2
                z: handle.pressed ? 3 : active ? 1 : 0
                visible: !model.coverSubtitles && begin < timeline.viewer.duration
                clip: true
                radius: 4
                color: kind === 0 ? (active ? "#835bbd" : "#654c90") : "#805732"
                opacity: shown ? 1 : 0.5
                border.color: cue.active || handle.containsMouse ? "white" : "transparent"
                Label {
                    x: 9; width: Math.max(0,parent.width-18)
                    anchors.verticalCenter: parent.verticalCenter
                    text: caption || timeline.app.kinds[kind]
                    textFormat: Text.PlainText
                    elide: Text.ElideRight
                    maximumLineCount: 1
                    color: "white"
                }
                Repeater {
                    model: cue.movable && cue.width >= 14 && (cue.active || handle.containsMouse) ? 2 : 0
                    Rectangle {
                        x: index ? cue.width-6 : 3
                        anchors.verticalCenter: parent.verticalCenter
                        width: 3; height: Math.min(20,cue.height-6); radius: 1
                        color: "#ece3ff"
                    }
                }
                MouseArea {
                    id: handle
                    anchors.fill: parent
                    hoverEnabled: true
                    preventStealing: true
                    property int mode: 0
                    property real origin
                    property int delta: 0
                    function edge(px) {
                        const grip = Math.min(9,width/3)
                        return px < grip ? 1 : px > width-grip ? 2 : 0
                    }
                    cursorShape: !cue.movable ? Qt.PointingHandCursor :
                        (pressed ? mode : edge(mouseX)) ? Qt.SizeHorCursor : pressed ? Qt.ClosedHandCursor : Qt.OpenHandCursor
                    ToolTip.visible: (containsMouse || pressed) && kind === 0 && !editor.visible
                    ToolTip.delay: pressed ? 0 : 600
                    ToolTip.text: pressed ? (cue.leftTime/1000).toFixed(3) + " s  –  " + (cue.rightTime/1000).toFixed(3) + " s" : locked ? "Phụ đề đã khóa" : "Nhấp đúp để sửa • Kéo hai mép để chỉnh thời gian"
                    onPressed: mouse => {
                        timeline.forceActiveFocus()
                        timeline.viewer.pause()
                        timeline.layerFocus = kind === 0
                        origin = mapToItem(lane.contentItem,mouse.x,0).x
                        mode = edge(mouse.x)
                        delta = 0
                    }
                    onPositionChanged: mouse => {
                        if (!pressed || !cue.movable || editor.visible) return
                        const dx = mapToItem(lane.contentItem,mouse.x,0).x - origin
                        const ms = Math.abs(dx)<3 ? 0 : Math.round(dx/timeline.scaleMs)
                        const low = mode === 2 ? begin+1-finish : -begin
                        const high = mode === 1 ? finish-begin-1 : timeline.viewer.duration-finish
                        delta = Math.max(low, Math.min(high, ms))
                    }
                    onCanceled: delta = 0
                    onReleased: {
                        if (editor.visible) return
                        if (delta && cue.movable) {
                            const times = {begin:cue.leftTime, finish:cue.rightTime}
                            delta = 0
                            timeline.app.layers.set(index,times)
                            timeline.app.persist()
                        }
                        if (index < timeline.app.layers.count) timeline.app.choose(index,true)
                    }
                    onDoubleClicked: if (cue.movable) timeline.editCaption(index)
                }
            }
        }
        Repeater {
            model: timeline.app.layers
            delegate: Item {
                id: group
                readonly property bool covering: !!model.coverSubtitles
                readonly property int layerIndex: index
                readonly property string title: timeline.app.kinds[kind]
                y: 25 + 2*timeline.trackHeight
                height: timeline.trackHeight-2
                width: lane.contentWidth
                opacity: shown ? 1 : 0.5
                Repeater {
                    model: group.covering ? timeline.app.subtitleWindows : []
                    delegate: Rectangle {
                        x: modelData.begin * timeline.scaleMs
                        width: Math.max(1,(modelData.finish-modelData.begin)*timeline.scaleMs)
                        height: group.height
                        radius: 3
                        clip: true
                        color: "#895631"
                        border.color: timeline.app.chosen === group.layerIndex ? "#ffdaac" : "transparent"
                        Label { x: 5; anchors.verticalCenter: parent.verticalCenter; text: group.title + " · Phụ đề" }
                        TapHandler {
                            onTapped: {
                                timeline.app.choose(group.layerIndex,false)
                                timeline.viewer.seek(modelData.begin)
                            }
                        }
                    }
                }
            }
        }
        Rectangle {
            x: Math.min(lane.contentWidth-1,timeline.viewer.position*timeline.scaleMs)
            z: 5; width: 2; height: parent.height-12; color: "#ff7979"
            Rectangle { x: -5; width: 12; height: 10; radius: 3; color: parent.color }
            onXChanged: if (timeline.viewer.playing && (x < lane.contentX || x >= lane.contentX+lane.width))
                lane.contentX = Math.min(lane.contentWidth-lane.width,Math.max(0,x-lane.width/4))
        }
    }
}

