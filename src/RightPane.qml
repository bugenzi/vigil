import QtCore
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

// The right side of the window: the graph (what Claude touched, as a map),
// the work log (what Claude changed in this chat, read from the chat itself)
// git (what changed in the repository) or skills (which ones Claude can use
// and which this chat used). A switch on top picks one; the
// choice is remembered.
Rectangle {
    id: right
    color: Style.window

    readonly property bool activeFocusInside: saved.tab === "git" ? changesPane.activeFocusInside
                                            : saved.tab === "graph" ? graph.activeFocus
                                            : saved.tab === "map" ? projectMapView.activeFocus
                                            : saved.tab === "skills" ? skillsPane.activeFocusInside
                                            : workLog.activeFocusInside
    readonly property string tab: saved.tab
    readonly property alias graph: graph
    readonly property alias mapView: projectMapView

    Settings {
        id: saved
        category: "rightPane"
        // The work log answers "what changed and why", so it comes first.
        // The graph is an extra view for when you want the map.
        property string tab: "worklog"
        // Bumped when the default tab changes, so it is shown once to people
        // who had the old default, without overriding a later choice.
        property int version: 0
        Component.onCompleted: {
            if (version < 2) {
                tab = "worklog";
                version = 2;
            }
        }
    }

    function focusList() {
        if (saved.tab === "git")
            changesPane.focusList();
        else if (saved.tab === "graph")
            graph.forceActiveFocus();
        else if (saved.tab === "map")
            projectMapView.forceActiveFocus();
        else if (saved.tab === "skills")
            skillsPane.focusList();
        else
            workLog.focusList();
    }

    // The project map (G).
    function showGraph() {
        saved.tab = "map";
        projectMapView.forceActiveFocus();
    }
    // Esc: leaves the map's replay or clears its pick, then the links'.
    function clearGraphSelection() {
        if (saved.tab === "map")
            return projectMapView.leave();
        if (graph.selectedId === "")
            return false;
        graph.select("");
        return true;
    }

    // Shows one file in the work log.
    function showWork(path) {
        saved.tab = "worklog";
        workLog.selectFile(path);
    }

    // Shows one file's git diff.
    function showGit(path) {
        saved.tab = "git";
        changesPane.selectFile(path);
    }

    // ---- Which folder git looks at.
    // Normally the chat's folder. When that is not inside a repository but
    // Claude edited files that are (say the chat runs in ~/Work and edits
    // ~/Work/app), git follows the newest edited file instead.
    property bool folderHasRepo: false

    function pickRepo() {
        const folder = win.folder;
        if (folderHasRepo || !folder)
            return;
        const files = transcript.fileSummary;
        if (files.length === 0)
            return;
        // Still inside the repository found before: nothing to do.
        const newest = files[0].path;
        if (repo.root !== "" && newest.startsWith(repo.root + "/"))
            return;
        // Try the newest edited file's folder first, then older ones.
        const tried = {};
        for (const f of files) {
            const dir = Style.dirName(f.path);
            if (!dir || tried[dir])
                continue;
            tried[dir] = true;
            repo.path = dir;
            if (repo.root !== "")
                return;
            if (Object.keys(tried).length >= 4)
                break;
        }
        if (repo.path !== folder)
            repo.path = folder;
    }

    Connections {
        target: win
        function onFolderChanged() {
            right.folderHasRepo = false;
            repo.path = win.folder;
            right.folderHasRepo = repo.root !== "";
            right.pickRepo();
        }
    }
    Connections {
        target: transcript
        function onTouchedFilesChanged() { right.pickRepo() }
        function onLoaded() {
            // A fallback picked for the previous chat may not fit this one.
            if (!right.folderHasRepo && repo.path !== win.folder)
                repo.path = win.folder;
            right.pickRepo();
        }
    }
    Component.onCompleted: {
        repo.path = win.folder;
        folderHasRepo = repo.root !== "";
        pickRepo();
    }

    ColumnLayout {
        anchors.fill: parent
        spacing: 0

        Rectangle {
            Layout.fillWidth: true
            Layout.preferredHeight: Math.max(Style.barHeight, tabSwitch.implicitHeight + 12)
            color: Style.panel

            SegmentedSwitch {
                id: tabSwitch
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                anchors.leftMargin: 8
                anchors.rightMargin: 8
                big: false
                stretch: true
                current: saved.tab
                options: [
                    { key: "worklog", label: transcript.fileSummary.length > 0
                          ? qsTr("Work log (%1)").arg(transcript.fileSummary.length) : qsTr("Work log") },
                    { key: "git", label: repo.files.length > 0
                          ? qsTr("Git (%1)").arg(repo.files.length) : qsTr("Git") },
                    { key: "skills", label: skillsPane.usedSkills.length > 0
                          ? qsTr("Skills (%1)").arg(skillsPane.usedSkills.length) : qsTr("Skills") },
                    { key: "map", label: qsTr("Map") },
                    { key: "graph", label: qsTr("Links") }
                ]
                onPicked: key => saved.tab = key
            }
            Rectangle {
                anchors.bottom: parent.bottom
                width: parent.width
                height: 1
                color: Style.hairline
            }
        }

        StackLayout {
            Layout.fillWidth: true
            Layout.fillHeight: true
            currentIndex: saved.tab === "git" ? 2 : saved.tab === "graph" ? 0 : saved.tab === "skills" ? 3
                          : saved.tab === "map" ? 4 : 1

            // The graph moves to a layer over the whole window in big view
            // and comes back here after, keeping its layout and selection.
            Item {
                id: graphSlot
                GraphView {
                    id: graph
                    parent: win.bigGraph && saved.tab === "graph" ? win.bigLayer : graphSlot
                    anchors.fill: parent
                    big: win.bigGraph
                    onBigRequested: on => win.bigGraph = on
                    onShowChanges: path => win.showFile(path)
                    onShowInChat: row => win.showChatRow(row)
                }
            }
            WorkLogPane {
                id: workLog
                onGitDiffRequested: path => right.showGit(path)
            }
            ChangesPane {
                id: changesPane
            }
            SkillsPane {
                id: skillsPane
            }
            // The project map; it also moves over the window in big view.
            Item {
                id: mapSlot
                ProjectMapView {
                    id: projectMapView
                    parent: win.bigGraph && saved.tab === "map" ? win.bigLayer : mapSlot
                    anchors.fill: parent
                    big: win.bigGraph
                    onBigRequested: on => win.bigGraph = on
                }
            }
        }
    }
}
