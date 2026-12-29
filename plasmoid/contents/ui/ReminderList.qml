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
        pointSize: Kirigami.Theme.defaultFont.pointSize * 1.1,
        bold: true
    })
    // Digits of equal width, so that the countdown does not jitter.
    readonly property font timeFont: Qt.font({
        family: Kirigami.Theme.defaultFont.family,
        pointSize: Kirigami.Theme.defaultFont.pointSize,
        features: { "tnum": 1 }
    })

    // Columns of the time, as wide as the longest text each can hold.
    readonly property real unitWidth: textWidth(["00m", "00w"])
    readonly property real dayWidth: textWidth(["yesterday", "tomorrow", "wednesday", "00.00.00"])
    readonly property real hourWidth: textWidth(["at 00:00"])
    readonly property real timesWidth: 2 * unitWidth + dayWidth + hourWidth + 2 * Kirigami.Units.smallSpacing + Kirigami.Units.largeSpacing

    // Room for a name of about 20 characters, the rest of a row is constant.
    readonly property real nameWidth: Math.ceil(nameMetrics.width)
    readonly property real rowWidth: nameWidth + timesWidth + 3 * Kirigami.Units.iconSizes.medium + 4 * Kirigami.Units.largeSpacing

    Layout.minimumWidth: Kirigami.Units.gridUnit * 18
    Layout.minimumHeight: Kirigami.Units.gridUnit * 6
    Layout.preferredWidth: rowWidth + view.leftMargin + view.rightMargin
    Layout.preferredHeight: Math.min(Kirigami.Units.gridUnit * 24, view.contentHeight + view.topMargin + view.bottomMargin)

    collapseMarginsHint: true

    TextMetrics {
        id: nameMetrics
        font: list.nameFont
        text: "Urodziny dziadka Jana"
    }

    FontMetrics {
        id: timeMetrics
        font: list.timeFont
    }

    function textWidth(texts) {
        return Math.ceil(Math.max(...texts.map(text => timeMetrics.advanceWidth(text))));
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

    contentItem: PlasmaComponents.ScrollView {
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
