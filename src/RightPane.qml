import QtCore
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

// The right side of the window: the work log (what Claude changed in this
// chat, read from the chat itself) or git (what changed in the repository).
// A big two-part switch on top picks one; the choice is remembered.
Rectangle {
    id: right
    color: Style.window

    readonly property bool activeFocusInside: saved.tab === "git" ? changesPane.activeFocusInside
                                                                  : workLog.activeFocusInside

    Settings {
        id: saved
        category: "rightPane"
        property string tab: "worklog"
    }

    function focusList() {
        if (saved.tab === "git")
            changesPane.focusList();
        else
            workLog.focusList();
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
            Layout.preferredHeight: tabSwitch.implicitHeight + 16
            color: Style.panel

            SegmentedSwitch {
                id: tabSwitch
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                anchors.leftMargin: 8
                anchors.rightMargin: 8
                big: !win.narrow
                stretch: true
                current: saved.tab
                options: [
                    { key: "worklog", label: transcript.fileSummary.length > 0
                          ? qsTr("Work log (%1)").arg(transcript.fileSummary.length) : qsTr("Work log") },
                    { key: "git", label: repo.files.length > 0
                          ? qsTr("Git (%1)").arg(repo.files.length) : qsTr("Git") }
                ]
                onPicked: key => saved.tab = key
            }
            Rectangle {
                anchors.bottom: parent.bottom
                width: parent.width
                height: 1
                color: Style.line
            }
        }

        StackLayout {
            Layout.fillWidth: true
            Layout.fillHeight: true
            currentIndex: saved.tab === "git" ? 1 : 0

            WorkLogPane {
                id: workLog
                onGitDiffRequested: path => right.showGit(path)
            }
            ChangesPane {
                id: changesPane
            }
        }
    }
}
