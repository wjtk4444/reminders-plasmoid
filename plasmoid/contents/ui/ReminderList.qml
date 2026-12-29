import QtQuick
import QtQuick.Layouts
import org.kde.plasma.components as PlasmaComponents
import org.kde.plasma.extras as PlasmaExtras
import org.kde.kirigami as Kirigami

PlasmaExtras.Representation {
    id: list

    required property var applet
    property alias model: view.model

    // Whether somebody can see the list: the clock stops when not.
    property bool shown: true

    // Reminder being edited, 0 if none.
    property int editedId: 0

    property double now: Date.now()

    readonly property font nameFont: Qt.font({
        family: Kirigami.Theme.defaultFont.family,
        pointSize: Kirigami.Theme.defaultFont.pointSize * 1.1
    })
    readonly property font unnamedFont: Qt.font({
        family: nameFont.family,
        pointSize: nameFont.pointSize,
        italic: true
    })
    // Digits of equal width, so that the countdown does not jitter.
    readonly property font timeFont: Qt.font({
        family: Kirigami.Theme.defaultFont.family,
        pointSize: Kirigami.Theme.defaultFont.pointSize,
        features: { "tnum": 1 }
    })

    // Columns as wide as what they show now. The name takes the rest.
    readonly property real leftWidth: columnWidth(leftTitle, item => applet.describeTime(item, now))
    readonly property real dueWidth: columnWidth(dueTitle, item => applet.describeWhen(item))
    // The fourth button is there only for repeating timers.
    readonly property real actionsWidth: buttonWidth * (hasRepeating() ? 4 : 3)
    property real buttonWidth: 0 // set by the rows
    readonly property real otherWidth: leftWidth + dueWidth + actionsWidth + 3 * columnSpacing + view.leftMargin + view.rightMargin
    readonly property real columnSpacing: Kirigami.Units.largeSpacing * 2

    Layout.minimumWidth: Math.max(Kirigami.Units.gridUnit * 18, Math.ceil(nameMetrics.advanceWidth("Urodziny dziadka")) + otherWidth)
    Layout.minimumHeight: Kirigami.Units.gridUnit * 8
    Layout.preferredWidth: Math.max(Layout.minimumWidth, Math.ceil(nameMetrics.advanceWidth("Urodziny dziadka Jana")) + otherWidth)
    Layout.preferredHeight: Kirigami.Units.gridUnit * 14

    collapseMarginsHint: true

    FontMetrics {
        id: nameMetrics
        font: list.nameFont
    }

    FontMetrics {
        id: timeMetrics
        font: list.timeFont
    }

    function hasRepeating() {
        applet.revision;
        for (let i = 0; i < view.count; ++i) {
            if (model.get(i).repeat !== "") {
                return true;
            }
        }
        return false;
    }

    function columnWidth(title, describe) {
        // Evaluated again on every change and every second.
        applet.revision;
        now;
        let width = title.implicitWidth;
        for (let i = 0; i < view.count; ++i) {
            width = Math.max(width, timeMetrics.advanceWidth(describe(model.get(i))));
        }
        return Math.ceil(width);
    }

    onShownChanged: {
        if (!shown) {
            editedId = 0;
        }
    }

    Timer {
        interval: 1000
        repeat: true
        triggeredOnStart: true
        running: list.shown
        onTriggered: list.now = Date.now()
    }

    component Title: PlasmaComponents.Label {
        opacity: 0.7
        textFormat: Text.PlainText
    }

    contentItem: ColumnLayout {
        spacing: 0

        RowLayout {
            visible: view.count > 0
            spacing: list.columnSpacing
            // As wide as the rows, also next to a scroll bar.
            Layout.fillWidth: false
            Layout.preferredWidth: view.width - view.leftMargin - view.rightMargin
            Layout.leftMargin: view.leftMargin
            Layout.topMargin: Kirigami.Units.smallSpacing
            Layout.bottomMargin: Kirigami.Units.smallSpacing

            Title {
                Layout.fillWidth: true
                text: "Name"
            }

            Title {
                id: leftTitle
                Layout.preferredWidth: list.leftWidth
                text: "Time left"
            }

            Title {
                id: dueTitle
                Layout.preferredWidth: list.dueWidth
                text: "Due"
            }

            Title {
                Layout.preferredWidth: list.actionsWidth
                horizontalAlignment: Text.AlignHCenter
                text: "Actions"
            }
        }

        Kirigami.Separator {
            visible: view.count > 0
            Layout.fillWidth: true
        }

        PlasmaComponents.ScrollView {
            Layout.fillWidth: true
            Layout.fillHeight: true
            PlasmaComponents.ScrollBar.horizontal.policy: PlasmaComponents.ScrollBar.AlwaysOff

            contentItem: ListView {
                id: view

                topMargin: Kirigami.Units.smallSpacing
                bottomMargin: Kirigami.Units.smallSpacing
                leftMargin: Kirigami.Units.largeSpacing
                rightMargin: Kirigami.Units.largeSpacing
                spacing: Kirigami.Units.smallSpacing
                clip: true

                delegate: ReminderRow {
                    width: view.width - view.leftMargin - view.rightMargin
                    applet: list.applet
                    reminderList: list
                    now: list.now
                }

                PlasmaExtras.PlaceholderMessage {
                    anchors.centerIn: parent
                    width: parent.width - Kirigami.Units.gridUnit * 4
                    visible: view.count === 0
                    iconName: "chronometer-symbolic"
                    text: "No reminders"
                    explanation: "Type rmd 10 tea in KRunner"
                }
            }
        }
    }
}
