import QtQuick
import QtQuick.Layouts
import org.kde.plasma.components as PlasmaComponents
import org.kde.plasma.extras as PlasmaExtras
import org.kde.kirigami as Kirigami

PlasmaExtras.Representation {
    id: list

    required property var applet
    property alias model: view.model

    // Ticks only while the popup is visible.
    property double now: Date.now()

    readonly property font nameFont: Qt.font({
        family: Kirigami.Theme.defaultFont.family,
        pointSize: Kirigami.Theme.defaultFont.pointSize * 1.1,
        bold: true
    })
    readonly property font timeFont: Qt.font({
        family: Kirigami.Theme.fixedWidthFont?.family ?? "monospace",
        pointSize: Kirigami.Theme.defaultFont.pointSize
    })

    // Room for a name of about 20 characters, the rest of a row is constant.
    readonly property real nameWidth: Math.ceil(nameMetrics.width)
    readonly property real rowWidth: nameWidth + Math.ceil(timeMetrics.width) + 3 * Kirigami.Units.iconSizes.medium + 4 * Kirigami.Units.largeSpacing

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

    TextMetrics {
        id: timeMetrics
        font: list.timeFont
        text: "00m 00s  wednesday at 00:00"
    }

    Timer {
        interval: 1000
        repeat: true
        triggeredOnStart: true
        running: list.applet.expanded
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
                now: list.now
                nameFont: list.nameFont
                timeFont: list.timeFont
                nameWidth: list.nameWidth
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
