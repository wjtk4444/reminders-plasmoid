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

    // Whether there is a button to undo a delete: only in the panel.
    property bool canUndo: false

    // Reminder being edited, 0 if none.
    property int editedId: 0

    property double now: Date.now()

    // Without this a restarted round would show "05m 01s" until the next tick.
    readonly property int revision: applet.revision
    onRevisionChanged: now = Date.now()

    readonly property font nameFont: Qt.font({
        family: Kirigami.Theme.defaultFont.family,
        pointSize: Kirigami.Theme.defaultFont.pointSize * 1.3
    })
    readonly property font unnamedFont: Qt.font({
        family: nameFont.family,
        pointSize: timeFont.pointSize,
        italic: true
    })
    // Digits of equal width, so that the countdown does not jitter.
    readonly property font timeFont: Qt.font({
        family: Kirigami.Theme.defaultFont.family,
        pointSize: Kirigami.Theme.defaultFont.pointSize * 1.15,
        features: { "tnum": 1 }
    })

    // Columns as wide as what they show now. The name takes the rest.
    readonly property real leftWidth: columnWidth(leftTitle, item => applet.describeTime(item, now))
    readonly property real wideDueWidth: columnWidth(dueTitle, item => applet.describeWhen(item))
    readonly property real tightDueWidth: columnWidth(dueTitle, item => inTwoLines(applet.describeWhen(item)))
    readonly property real dueWidth: tight ? tightDueWidth : wideDueWidth
    readonly property real actionsWidth: 4 * buttonWidth
    property real buttonWidth: 0 // set by the rows
    readonly property real columnSpacing: tight ? Kirigami.Units.largeSpacing : Kirigami.Units.largeSpacing * 2

    // When there is little room for the name, "Due" takes two lines. The
    // separate window can be this narrow.
    readonly property real wideWidth: nameWidth("Urodziny dziadka") + leftWidth + wideDueWidth + actionsWidth
        + 6 * Kirigami.Units.largeSpacing + view.leftMargin + view.rightMargin
    readonly property real tightWidth: nameWidth("Urodziny") + leftWidth + tightDueWidth + actionsWidth
        + 3 * Kirigami.Units.largeSpacing + view.leftMargin + view.rightMargin
    readonly property bool tight: width < wideWidth

    readonly property real rowHeight: Kirigami.Units.gridUnit * 2.25

    // A longer name goes on in a second line.
    Layout.minimumWidth: Math.max(Kirigami.Units.gridUnit * 18, tightWidth)
    Layout.minimumHeight: Kirigami.Units.gridUnit * 8
    Layout.preferredWidth: Math.max(Layout.minimumWidth, wideWidth)
    // Room for one more row, at least 3 and at most 7.
    Layout.preferredHeight: Kirigami.Units.gridUnit * 2.5 + rowHeight * Math.max(3, Math.min(view.count + 1, 7))

    collapseMarginsHint: true

    FontMetrics {
        id: nameMetrics
        font: list.nameFont
    }

    FontMetrics {
        id: timeMetrics
        font: list.timeFont
    }

    function nameWidth(name) {
        return Math.ceil(nameMetrics.advanceWidth(name));
    }

    // "today at 15:30" and "every 5m, 2/4"
    function inTwoLines(text) {
        return text.replace(" at ", "\nat ").replace(", ", "\n");
    }

    function columnWidth(title, describe) {
        // Evaluated again on every change and every second.
        applet.revision;
        now;
        let width = title.implicitWidth;
        for (let i = 0; i < view.count; ++i) {
            width = Math.max(width, ...describe(model.get(i)).split("\n").map(line => timeMetrics.advanceWidth(line)));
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
                spacing: 0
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
