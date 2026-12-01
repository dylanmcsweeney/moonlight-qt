import QtQuick 2.9
import QtQuick.Controls 2.5
import QtQuick.Layouts 1.3
import QtQuick.Window 2.2
import QtQuick.Controls.Material 2.2

import ComputerManager 1.0
import AutoUpdateChecker 1.0
import StreamingPreferences 1.0
import StreamProfileManager 1.0
import SystemProperties 1.0
import SdlGamepadKeyNavigation 1.0
import "PopupFocus.js" as PopupFocus
import "PendingDialogActions.js" as PendingDialogActions

ApplicationWindow {
    // This is the Qt Quick render-pass clear color. Windows resize gaps are
    // handled separately by the DirectComposition setup in UiRendererManager.
    color: "#303030"

    property bool pollingActive: false
    property bool initialPcWindowSizeApplied: false
    property real initialPcWindowWidth: 0
    property real initialPcWindowHeight: 0
    property var pendingExternalSettingsAction: null
    property var pendingExternalReload: null
    property string pendingGlobalCloseAction: ""
    readonly property int appToolbarBaseMinimumWidth: 900
    readonly property int appToolbarRightReserve: 150
    readonly property int appToolbarTitleGap: 18
    readonly property int appToolbarMinimumWidth:
        !StreamingPreferences.showPcProfileControls ?
            appToolbarBaseMinimumWidth :
            Math.ceil(Math.max(
                appToolbarBaseMinimumWidth,
                appTitleMetrics.width +
                    2 * (appProfileToolbarGroup.width +
                         appToolbarTitleGap + appToolbarRightReserve)))

    // Set by SettingsView to force the back operation to pop all
    // pages except the initial view. This is required when doing
    // a retranslate() because AppView breaks for some reason.
    property bool clearOnBack: false

    id: window
    width: 1280
    height: 600

    function fitInitialPcWindow(itemCount, cellWidth, cellHeight,
                                itemWidth, itemHeight) {
        if (initialPcWindowSizeApplied ||
                !SystemProperties.hasDesktopEnvironment ||
                StreamingPreferences.uiDisplayMode !=
                    StreamingPreferences.UI_WINDOWED) {
            return
        }

        initialPcWindowSizeApplied = true

        var availableWidth = Screen.desktopAvailableWidth
        var availableHeight = Screen.desktopAvailableHeight
        var margin = 20
        var maximumColumns = Math.max(
            1, Math.floor((availableWidth - 2 * margin) / cellWidth))
        var columns = Math.max(
            1, Math.min(Math.max(itemCount, 1), maximumColumns, 4))
        var rows = Math.max(
            1, Math.ceil(Math.max(itemCount, 1) / columns))
        var visibleWidth = (columns - 1) * cellWidth + itemWidth
        var visibleHeight = (rows - 1) * cellHeight + itemHeight

        initialPcWindowWidth = Math.min(
            availableWidth,
            Math.max(700, visibleWidth + 2 * margin))
        initialPcWindowHeight = Math.min(
            availableHeight,
            toolBar.height + visibleHeight + 2 * margin)
        initialPcWindowFitTimer.restart()
    }

    function fitWindowForView(preferredWidth, preferredHeight, allowShrink) {
        if (!SystemProperties.hasDesktopEnvironment ||
                StreamingPreferences.uiDisplayMode !=
                    StreamingPreferences.UI_WINDOWED) {
            return
        }

        var margin = 8
        var availableY = Screen.virtualY
        var availableWidth = Screen.desktopAvailableWidth
        var availableHeight = Screen.desktopAvailableHeight
        var availableBottom = availableY + availableHeight
        var maxWidth = Math.floor(availableWidth * 0.95)
        var maxHeight = Math.min(Math.floor(availableHeight * 0.90),
                                 availableBottom - y - margin)
        var minWidth = allowShrink ? 700 : Math.min(Math.max(700, width), maxWidth)
        var minHeight = allowShrink ? 450 : Math.min(Math.max(450, height), maxHeight)
        var newWidth = Math.max(minWidth,
                                Math.min(maxWidth,
                                         Math.max(700, preferredWidth)))
        var newHeight = Math.max(minHeight,
                                 Math.min(maxHeight,
                                          Math.max(450, preferredHeight)))

        if (Math.abs(width - newWidth) > 2) {
            width = newWidth
        }
        if (Math.abs(height - newHeight) > 2) {
            height = newHeight
        }

        if (stackView.currentItem &&
                stackView.currentItem.updateMargins) {
            stackView.currentItem.updateMargins()
        }
    }

    Timer {
        id: initialPcWindowFitTimer
        interval: 50
        repeat: false

        onTriggered: {
            // Apply this after show() and the first StackView layout pass.
            // Otherwise the platform window can retain main.qml's initial
            // 1280x600 geometry even though the PC grid has already loaded.
            window.width = window.initialPcWindowWidth
            window.height = window.initialPcWindowHeight

            if (stackView.currentItem &&
                    stackView.currentItem.updateMargins) {
                stackView.currentItem.updateMargins()
            }
        }
    }

    onClosing: function(close) {
        if (stackView.currentItem &&
                stackView.currentItem.requestApplicationClose &&
                stackView.currentItem.requestApplicationClose()) {
            close.accepted = false
        } else if (StreamProfileManager.localSettingsDirty) {
            close.accepted = false
            pendingGlobalCloseAction = "window"
            globalUnsavedSettingsDialog.open()
        }
    }

    // This function runs prior to creation of the initial StackView item
    function doEarlyInit() {
        // Override the background color to Material 2 colors for Qt 6.5+
        // in order to improve contrast between GFE's placeholder box art
        // and the background of the app grid.
        if (SystemProperties.usesMaterial3Theme) {
            Material.background = "#303030"
        }

        SdlGamepadKeyNavigation.enable()
    }

    Component.onCompleted: {
        // Show the window according to the user's preferences
        if (SystemProperties.hasDesktopEnvironment) {
            if (StreamingPreferences.uiDisplayMode == StreamingPreferences.UI_MAXIMIZED) {
                window.showMaximized()
            }
            else if (StreamingPreferences.uiDisplayMode == StreamingPreferences.UI_FULLSCREEN) {
                window.showFullScreen()
            }
            else {
                window.show()
            }
        } else {
            window.showFullScreen()
        }

        // Display any modal dialogs for configuration warnings
        if (UiStartupRecovery &&
                (UiStartupRecovery.recoveryActive ||
                 UiStartupRecovery.safeUiActive ||
                 UiStartupRecovery.warning.length > 0)) {
            startupRecoveryDialog.open()
        }
        if (isGuiLaunch) {
            if (StreamingPreferences.configurationWarnings && SystemProperties.isWow64) {
                wow64Dialog.open()
            }

            // Hardware acceleration and unmapped gamepads are checked asynchronously
            SystemProperties.hasHardwareAccelerationChanged.connect(hasHardwareAccelerationChanged)
            SystemProperties.unmappedGamepadsChanged.connect(hasUnmappedGamepadsChanged)
            SystemProperties.startAsyncLoad()
        }
    }

    Connections {
        target: UiRendererManager

        function onSoftwareD3D12Detected(adapterName) {
            if (isGuiLaunch) {
                softwareD3D12Dialog.adapterName = adapterName
                softwareD3D12Dialog.open()
            }
        }
    }

    function hasHardwareAccelerationChanged() {
        if (StreamingPreferences.configurationWarnings && !SystemProperties.hasHardwareAcceleration) {
            if (SystemProperties.isRunningXWayland) {
                xWaylandDialog.open()
            }
            else {
                noHwDecoderDialog.open()
            }
        }
    }

    function hasUnmappedGamepadsChanged() {
        if (StreamingPreferences.configurationWarnings && SystemProperties.unmappedGamepads) {
            unmappedGamepadDialog.unmappedGamepads = SystemProperties.unmappedGamepads
            unmappedGamepadDialog.open()
        }
    }

    // It would be better to use TextMetrics here, but it always lays out
    // the text slightly more compactly than real Text does in ToolTip,
    // causing unexpected line breaks to be inserted
    Text {
        id: tooltipTextLayoutHelper
        visible: false
        font: ToolTip.toolTip.font
        text: ToolTip.toolTip.text
    }

    // This configures the maximum width of the singleton attached QML ToolTip. If left unconstrained,
    // it will never insert a line break and just extend on forever.
    ToolTip.toolTip.contentWidth: Math.min(tooltipTextLayoutHelper.width, 400)

    function goBack() {
        if (stackView.currentItem && stackView.currentItem.requestClose &&
                stackView.currentItem.requestClose()) {
            return
        }

        if (clearOnBack) {
            // Pop all items except the first one
            stackView.pop(null)
            clearOnBack = false
        }
        else {
            stackView.pop()
        }
    }

    StackView {
        id: stackView
        property bool focusViewAfterDialog: false
        anchors.fill: parent
        focus: true

        Component.onCompleted: {
            // Perform our early initialization before constructing
            // the initial view and pushing it to the StackView
            doEarlyInit()
            push(initialView)
        }

        onCurrentItemChanged: {
            // Ensure focus travels to the next view when going back
            PopupFocus.focusCurrentView(stackView)
        }

        Window.onActiveFocusItemChanged: PopupFocus.keepModalFocus(Overlay.overlay)

        Keys.onEscapePressed: {
            if (PopupFocus.rejectTopModal()) {
                return
            }
            if (depth > 1) {
                goBack()
            }
            else {
                quitConfirmationDialog.open()
            }
        }

        Keys.onBackPressed: {
            if (PopupFocus.rejectTopModal()) {
                return
            }
            if (depth > 1) {
                goBack()
            }
            else {
                quitConfirmationDialog.open()
            }
        }

        // This is a keypress we've reserved for letting the
        // SdlGamepadKeyNavigation object tell us to show settings
        // when Menu is consumed by a focused control.
        Keys.onHangupPressed: {
            settingsButton.clicked()
        }
    }

    // This timer keeps us polling for 5 minutes of inactivity
    // to allow the user to work with Moonlight on a second display
    // while dealing with configuration issues. This will ensure
    // machines come online even if the input focus isn't on Moonlight.
    Timer {
        id: inactivityTimer
        interval: 5 * 60000
        onTriggered: {
            if (!active && pollingActive) {
                ComputerManager.stopPollingAsync()
                pollingActive = false
            }
        }
    }

    onVisibleChanged: {
        // CLI commands manage polling through ComputerSeeker. The window
        // owns polling only for a normal GUI launch.
        if (isGuiLaunch) {
            // When we become invisible while streaming is going on,
            // stop polling immediately.
            if (!visible) {
                inactivityTimer.stop()

                if (pollingActive) {
                    ComputerManager.stopPollingAsync()
                    pollingActive = false
                }
            }
            else if (active) {
                // When we become visible and active again, start polling
                inactivityTimer.stop()

                // Restart polling if it was stopped
                if (!pollingActive) {
                    ComputerManager.startPolling()
                    pollingActive = true
                }
            }
        }

        // Poll for gamepad input only when the window is in focus
        SdlGamepadKeyNavigation.notifyWindowFocus(visible && active)
    }

    onActiveChanged: {
        // CLI commands manage polling through ComputerSeeker. The window
        // owns polling only for a normal GUI launch.
        if (isGuiLaunch) {
            if (active) {
                // Stop the inactivity timer
                inactivityTimer.stop()

                // Restart polling if it was stopped
                if (!pollingActive) {
                    ComputerManager.startPolling()
                    pollingActive = true
                }
            }
            else {
                // Start the inactivity timer to stop polling
                // if focus does not return within a few minutes.
                inactivityTimer.restart()
            }
        }

        // Poll for gamepad input only when the window is in focus
        SdlGamepadKeyNavigation.notifyWindowFocus(visible && active)
    }

    function navigateTo(url, objectType)
    {
        var existingItem = stackView.find(function(item, index) {
            return item instanceof objectType
        })

        if (existingItem !== null) {
            // Pop to the existing item
            stackView.pop(existingItem)
        }
        else {
            // Create a new item
            stackView.push(url)
        }
    }

    function openProfileEditor(editor)
    {
        requestSettingsAccess(function() {
            var editorObject = typeof editor === "function" ? editor() : editor
            stackView.push("qrc:/gui/SettingsView.qml",
                           {"profileEditor": editorObject})
        })
    }

    function requestSettingsAccess(action)
    {
        var result = StreamProfileManager.checkForExternalChanges()
        if (result.error) {
            externalSettingsErrorDialog.text =
                    qsTr("Moonlight could not check for settings changes from another instance: %1")
                        .arg(result.error)
            externalSettingsErrorDialog.open()
            return false
        }

        if (result.changed) {
            pendingExternalSettingsAction = action
            externalSettingsDialog.instanceNumber = result.instanceNumber
            externalSettingsDialog.changedAt = result.changedAt
            externalSettingsDialog.open()
            return false
        }

        action()
        return true
    }

    function showSettingsError(message)
    {
        externalSettingsErrorDialog.text = message ? message :
                qsTr("Moonlight could not save the local settings.")
        externalSettingsErrorDialog.open()
    }

    function finishExternalSettingsAction()
    {
        var action = pendingExternalSettingsAction
        pendingExternalSettingsAction = null
        pendingExternalReload = null
        if (action) {
            action()
        }
    }

    function requestConfirmedQuit() {
        if (stackView.currentItem &&
                stackView.currentItem.requestApplicationClose &&
                stackView.currentItem.requestApplicationClose()) {
            return false
        }
        if (StreamProfileManager.localSettingsDirty) {
            pendingGlobalCloseAction = "quit"
            globalUnsavedSettingsDialog.open()
            return false
        }
        Qt.quit()
        return true
    }

    function saveAndFinishGlobalClose() {
        requestSettingsAccess(function() {
            if (!StreamProfileManager.saveLocalSnapshot()) {
                showSettingsError(StreamProfileManager.lastError)
                return
            }
            globalUnsavedSettingsDialog.close()
            finishGlobalClose()
        })
    }

    function discardAndFinishGlobalClose() {
        if (!StreamProfileManager.discardLocalChanges()) {
            showSettingsError(StreamProfileManager.lastError)
            return
        }
        globalUnsavedSettingsDialog.close()
        finishGlobalClose()
    }

    function finishGlobalClose() {
        var closeAction = pendingGlobalCloseAction
        pendingGlobalCloseAction = ""
        if (closeAction === "quit") {
            requestConfirmedQuit()
        } else if (closeAction === "window") {
            window.close()
        }
    }

    function reloadExternalSettings()
    {
        externalSettingsDialog.close()
        var appSettingsPage = stackView.find(function(item) {
            return item instanceof AppSettingsView
        })
        if (StreamProfileManager.localSettingsDirty ||
                (appSettingsPage && appSettingsPage.appPreferencesDirty)) {
            externalReloadLocalChangesDialog.open()
            return
        }
        applyExternalSettingsReload()
    }

    function applyExternalSettingsReload(discardLocalChanges)
    {
        var hostUuid = ""
        if (stackView.currentItem && stackView.currentItem.profileEditor) {
            hostUuid = stackView.currentItem.profileEditor.hostUuid
        } else if (stackView.currentItem && stackView.currentItem.hostUuid) {
            hostUuid = stackView.currentItem.hostUuid
        }
        var result = StreamProfileManager.reloadSnapshot(
                    hostUuid, discardLocalChanges === true)
        if (result.error) {
            pendingExternalSettingsAction = null
            externalSettingsErrorDialog.text =
                    qsTr("Moonlight could not reload settings from another instance: %1")
                        .arg(result.error)
            externalSettingsErrorDialog.open()
            return
        }

        var appSettingsPage = stackView.find(function(item) {
            return item instanceof AppSettingsView
        })
        if (appSettingsPage) {
            appSettingsPage.appPreferencesDirty = false
            appSettingsPage.refreshControls()
        }

        if (stackView.currentItem &&
                stackView.currentItem.refreshSettingsAfterExternalReload) {
            stackView.currentItem.refreshSettingsAfterExternalReload()
        } else if (stackView.currentItem &&
                   stackView.currentItem.refreshProfileControls) {
            stackView.currentItem.refreshProfileControls()
        }

        pendingExternalReload = result
        var editorPage = stackView.find(function(item) {
            return item instanceof SettingsView
        })
        var editorIsTemplate = editorPage && editorPage.profileEditor &&
                editorPage.profileEditor.templateMode
        var editorMatchesActive = editorPage && editorPage.profileEditor &&
                !editorIsTemplate && result.activeSettingsChanged &&
                editorPage.profileEditor.profileId === result.oldActiveProfileId
        var editorMatchesTemplate = editorIsTemplate &&
                result.templateSettingsChanged
        var editorMatches = editorMatchesActive || editorMatchesTemplate

        if (editorMatches && editorPage.profileEditor.dirty) {
            reloadEditorChangesDialog.templateEditor = editorMatchesTemplate
            reloadEditorChangesDialog.open()
            return
        }

        if (editorMatches) {
            editorPage.reloadProfileEditor(result.activeProfileId)
        }
        finishExternalSettingsAction()
    }

    function saveLocalAndReloadExternalSettings()
    {
        externalReloadLocalChangesDialog.close()
        if (!StreamProfileManager.acknowledgeExternalChanges()) {
            pendingExternalSettingsAction = null
            showSettingsError(StreamProfileManager.lastError)
            return
        }
        var appSettingsPage = stackView.find(function(item) {
            return item instanceof AppSettingsView
        })
        var saved = true
        if (appSettingsPage && appSettingsPage.appPreferencesDirty) {
            saved = StreamingPreferences.save()
            if (saved) {
                appSettingsPage.appPreferencesDirty = false
            }
        }
        if (saved && StreamProfileManager.localSettingsDirty) {
            saved = StreamProfileManager.saveLocalSnapshot()
        }
        if (!saved) {
            pendingExternalSettingsAction = null
            showSettingsError(StreamProfileManager.lastError)
            return
        }
        if (appSettingsPage) {
            appSettingsPage.appPreferencesDirty = false
        }
        applyExternalSettingsReload()
    }

    function discardLocalAndReloadExternalSettings()
    {
        externalReloadLocalChangesDialog.close()
        applyExternalSettingsReload(true)
    }

    function overrideExternalSettings()
    {
        externalSettingsDialog.close()
        var editorPage = stackView.find(function(item) {
            return item instanceof SettingsView
        })
        var appSettingsPage = stackView.find(function(item) {
            return item instanceof AppSettingsView
        })
        var success
        if (editorPage && editorPage.profileEditor &&
                editorPage.profileEditor.dirty) {
            success = editorPage.profileEditor.save(true)
            if (success && appSettingsPage &&
                    appSettingsPage.appPreferencesDirty) {
                success = StreamProfileManager.overrideExternalChanges()
            }
        } else {
            success = StreamProfileManager.overrideExternalChanges()
        }

        if (!success) {
            pendingExternalSettingsAction = null
            var editorError = editorPage && editorPage.profileEditor ?
                                  editorPage.profileEditor.lastError : ""
            showSettingsError(editorError ? editorError :
                                          StreamProfileManager.lastError)
            return
        }

        if (appSettingsPage) {
            appSettingsPage.appPreferencesDirty = false
        }

        finishExternalSettingsAction()
    }

    function ignoreExternalSettings()
    {
        externalSettingsDialog.close()
        if (!StreamProfileManager.acknowledgeExternalChanges()) {
            pendingExternalSettingsAction = null
            showSettingsError(StreamProfileManager.lastError)
            return
        }
        finishExternalSettingsAction()
    }

    NavigableDialog {
        id: externalSettingsDialog
        property int instanceNumber: 0
        property string changedAt: ""
        title: qsTr("Settings Changed in Another Instance")
        modal: true
        onRejected: PendingDialogActions.cancelExternalSettingsAction(window)

        contentItem: ColumnLayout {
            spacing: 8
            Label {
                Layout.maximumWidth: 420
                wrapMode: Text.Wrap
                text: qsTr("Moonlight instance %1 changed shared settings%2.")
                          .arg(externalSettingsDialog.instanceNumber)
                          .arg(externalSettingsDialog.changedAt ?
                                   qsTr(" at %1").arg(externalSettingsDialog.changedAt) : "")
            }
            Label {
                Layout.maximumWidth: 420
                wrapMode: Text.Wrap
                text: qsTr("Instance numbers are advisory and can change between launches. Choose how this instance should handle the newer settings.")
            }
        }

        footer: DialogButtonBox {
            Button {
                text: qsTr("Reload")
                DialogButtonBox.buttonRole: DialogButtonBox.AcceptRole
                onClicked: window.reloadExternalSettings()
            }
            Button {
                text: qsTr("Override")
                DialogButtonBox.buttonRole: DialogButtonBox.DestructiveRole
                onClicked: window.overrideExternalSettings()
            }
            Button {
                text: qsTr("Ignore")
                DialogButtonBox.buttonRole: DialogButtonBox.ActionRole
                onClicked: window.ignoreExternalSettings()
            }
        }
    }

    NavigableDialog {
        id: reloadEditorChangesDialog
        property bool templateEditor: false
        title: templateEditor ? qsTr("Default Profile Template Changed") :
                               qsTr("Active Profile Changed")
        modal: true
        onRejected: PendingDialogActions.cancelExternalSettingsAction(window)

        contentItem: Label {
            width: 420
            wrapMode: Text.Wrap
            text: reloadEditorChangesDialog.templateEditor ?
                      qsTr("The default profile template changed in another instance. Save this editor's local values over the shared template, or discard them and reload the template?") :
                      qsTr("The active profile changed in another instance. Save this editor's local values over the shared profile, or discard them and reload the active profile?")
        }

        footer: DialogButtonBox {
            Button {
                text: qsTr("Save Local")
                DialogButtonBox.buttonRole: DialogButtonBox.AcceptRole
                onClicked: {
                    reloadEditorChangesDialog.close()
                    var editorPage = stackView.find(function(item) {
                        return item instanceof SettingsView
                    })
                    if (!editorPage || !editorPage.profileEditor.save(true)) {
                        pendingExternalSettingsAction = null
                        pendingExternalReload = null
                        showSettingsError(editorPage &&
                                          editorPage.profileEditor ?
                                              editorPage.profileEditor.lastError :
                                              StreamProfileManager.lastError)
                        return
                    }
                    finishExternalSettingsAction()
                }
            }
            Button {
                text: qsTr("Discard and Reload")
                DialogButtonBox.buttonRole: DialogButtonBox.DestructiveRole
                onClicked: {
                    reloadEditorChangesDialog.close()
                    var editorPage = stackView.find(function(item) {
                        return item instanceof SettingsView
                    })
                    if (editorPage && pendingExternalReload) {
                        editorPage.profileEditor.discardChanges()
                        editorPage.reloadProfileEditor(
                                    pendingExternalReload.activeProfileId)
                    }
                    finishExternalSettingsAction()
                }
            }
            Button {
                text: qsTr("Keep Editing")
                DialogButtonBox.buttonRole: DialogButtonBox.RejectRole
                onClicked: {
                    reloadEditorChangesDialog.close()
                    pendingExternalSettingsAction = null
                    pendingExternalReload = null
                }
            }
        }
    }

    NavigableDialog {
        id: externalReloadLocalChangesDialog
        title: qsTr("Local Settings Changed")
        modal: true
        onRejected: PendingDialogActions.cancelExternalSettingsAction(window)

        contentItem: Label {
            width: 420
            wrapMode: Text.Wrap
            text: qsTr("This instance has local settings changes. Save them before reloading, or discard them and reload the shared settings?")
        }

        footer: DialogButtonBox {
            Button {
                text: qsTr("Save Local")
                DialogButtonBox.buttonRole: DialogButtonBox.AcceptRole
                onClicked: window.saveLocalAndReloadExternalSettings()
            }
            Button {
                text: qsTr("Discard and Reload")
                DialogButtonBox.buttonRole: DialogButtonBox.DestructiveRole
                onClicked: window.discardLocalAndReloadExternalSettings()
            }
            Button {
                text: qsTr("Keep Editing")
                DialogButtonBox.buttonRole: DialogButtonBox.RejectRole
                onClicked: {
                    externalReloadLocalChangesDialog.close()
                    pendingExternalSettingsAction = null
                }
            }
        }
    }

    NavigableMessageDialog {
        id: externalSettingsErrorDialog
        standardButtons: Dialog.Ok
    }

    NavigableDialog {
        id: globalUnsavedSettingsDialog
        title: qsTr("Unsaved Local Settings")
        modal: true
        onRejected: PendingDialogActions.cancelGlobalCloseAction(window)

        Label {
            width: 420
            wrapMode: Text.Wrap
            text: qsTr("This instance has local settings changes. Save them before closing, discard them, or cancel?")
        }

        footer: DialogButtonBox {
            Button {
                text: qsTr("Save")
                DialogButtonBox.buttonRole: DialogButtonBox.AcceptRole
                onClicked: window.saveAndFinishGlobalClose()
            }
            Button {
                text: qsTr("Discard")
                DialogButtonBox.buttonRole: DialogButtonBox.DestructiveRole
                onClicked: window.discardAndFinishGlobalClose()
            }
            Button {
                text: qsTr("Cancel")
                DialogButtonBox.buttonRole: DialogButtonBox.RejectRole
                onClicked: {
                    pendingGlobalCloseAction = ""
                    globalUnsavedSettingsDialog.close()
                }
            }
        }
    }

    header: ToolBar {
        id: toolBar
        height: 60
        anchors.topMargin: 5
        anchors.bottomMargin: 5

        Label {
            id: titleLabel
            visible: toolBar.width > 700
            anchors.fill: parent
            text: stackView.currentItem.objectName
            font.pointSize: 20
            elide: Label.ElideRight
            horizontalAlignment: Qt.AlignHCenter
            verticalAlignment: Qt.AlignVCenter
        }

        RowLayout {
            spacing: 10
            anchors.leftMargin: 10
            anchors.rightMargin: 10
            anchors.fill: parent

            NavigableToolButton {
                // Only make the button visible if the user has navigated somewhere.
                visible: stackView.depth > 1

                iconSource: "qrc:/res/arrow_left.svg"

                onClicked: goBack()

                Keys.onDownPressed: {
                    stackView.currentItem.forceActiveFocus(Qt.TabFocus)
                }
            }

            // This label will appear when the window gets too small and
            // we need to ensure the toolbar controls don't collide
            Label {
                id: titleRowLabel
                font.pointSize: titleLabel.font.pointSize
                elide: Label.ElideRight
                horizontalAlignment: Qt.AlignHCenter
                verticalAlignment: Qt.AlignVCenter
                Layout.fillWidth: true

                // We need this label to always be visible so it can occupy
                // the remaining space in the RowLayout. To "hide" it, we
                // just set the text to empty string.
                text: !titleLabel.visible ? stackView.currentItem.objectName : ""
            }

            Label {
                id: versionLabel
                visible: stackView.currentItem instanceof SettingsView ||
                         stackView.currentItem instanceof AppSettingsView
                text: qsTr("Version %1").arg(SystemProperties.versionString)
                font.pointSize: 12
                horizontalAlignment: Qt.AlignRight
                verticalAlignment: Qt.AlignVCenter
            }

            NavigableToolButton {
                id: discordButton
                visible: SystemProperties.hasBrowser &&
                         (stackView.currentItem instanceof SettingsView ||
                          stackView.currentItem instanceof AppSettingsView)

                iconSource: "qrc:/res/discord.svg"

                ToolTip.delay: 1000
                ToolTip.timeout: 3000
                ToolTip.visible: hovered
                ToolTip.text: qsTr("Join our community on Discord")

                // TODO need to make sure browser is brought to foreground.
                onClicked: Qt.openUrlExternally("https://moonlight-stream.org/discord");

                Keys.onDownPressed: {
                    stackView.currentItem.forceActiveFocus(Qt.TabFocus)
                }
            }

            NavigableToolButton {
                id: addPcButton
                visible: stackView.currentItem instanceof PcView

                iconSource:  "qrc:/res/ic_add_to_queue_white_48px.svg"

                ToolTip.delay: 1000
                ToolTip.timeout: 3000
                ToolTip.visible: hovered
                ToolTip.text: qsTr("Add PC manually") + (newPcShortcut.nativeText ? (" ("+newPcShortcut.nativeText+")") : "")

                Shortcut {
                    id: newPcShortcut
                    sequence: StandardKey.New
                    onActivated: addPcButton.clicked()
                }

                onClicked: {
                    addPcDialog.open()
                }

                Keys.onDownPressed: {
                    stackView.currentItem.forceActiveFocus(Qt.TabFocus)
                }
            }

            NavigableToolButton {
                property string browserUrl: ""

                id: updateButton

                iconSource: "qrc:/res/update.svg"

                ToolTip.delay: 1000
                ToolTip.timeout: 3000
                ToolTip.visible: hovered || visible

                // Invisible until we get a callback notifying us that
                // an update is available
                visible: false

                onClicked: {
                    if (SystemProperties.hasBrowser) {
                        Qt.openUrlExternally(browserUrl);
                    }
                }

                function updateAvailable(version, url)
                {
                    ToolTip.text = qsTr("Update available for Moonlight: Version %1").arg(version)
                    updateButton.browserUrl = url
                    updateButton.visible = true
                }

                Component.onCompleted: {
                    AutoUpdateChecker.onUpdateAvailable.connect(updateAvailable)
                    AutoUpdateChecker.start()
                }

                Keys.onDownPressed: {
                    stackView.currentItem.forceActiveFocus(Qt.TabFocus)
                }
            }

            NavigableToolButton {
                id: helpButton
                visible: SystemProperties.hasBrowser

                iconSource: "qrc:/res/question_mark.svg"

                ToolTip.delay: 1000
                ToolTip.timeout: 3000
                ToolTip.visible: hovered
                ToolTip.text: qsTr("Help") + (helpShortcut.nativeText ? (" ("+helpShortcut.nativeText+")") : "")

                Shortcut {
                    id: helpShortcut
                    sequence: StandardKey.HelpContents
                    onActivated: helpButton.clicked()
                }

                // TODO need to make sure browser is brought to foreground.
                onClicked: Qt.openUrlExternally("https://github.com/moonlight-stream/moonlight-docs/wiki/Setup-Guide");

                Keys.onDownPressed: {
                    stackView.currentItem.forceActiveFocus(Qt.TabFocus)
                }
            }

            NavigableToolButton {
                // TODO: Implement gamepad mapping then unhide this button
                visible: false

                ToolTip.delay: 1000
                ToolTip.timeout: 3000
                ToolTip.visible: hovered
                ToolTip.text: qsTr("Gamepad Mapper")

                iconSource: "qrc:/res/ic_videogame_asset_white_48px.svg"

                onClicked: navigateTo("qrc:/gui/GamepadMapper.qml", GamepadMapper)

                Keys.onDownPressed: {
                    stackView.currentItem.forceActiveFocus(Qt.TabFocus)
                }
            }

            NavigableToolButton {
                id: settingsButton

                iconSource:  "qrc:/res/settings.svg"

                onClicked: {
                    requestSettingsAccess(function() {
                        if (stackView.currentItem &&
                                stackView.currentItem.requestGlobalSettings &&
                                stackView.currentItem.requestGlobalSettings()) {
                            return
                        }
                        navigateTo("qrc:/gui/AppSettingsView.qml", AppSettingsView)
                    })
                }

                Keys.onDownPressed: {
                    stackView.currentItem.forceActiveFocus(Qt.TabFocus)
                }

                Shortcut {
                    id: settingsShortcut
                    sequence: StandardKey.Preferences
                    onActivated: settingsButton.clicked()
                }

                ToolTip.delay: 1000
                ToolTip.timeout: 3000
                ToolTip.visible: hovered
                ToolTip.text: qsTr("Settings") + (settingsShortcut.nativeText ? (" ("+settingsShortcut.nativeText+")") : "")
            }
        }

        TextMetrics {
            id: appTitleMetrics
            font: titleLabel.font
            text: stackView.currentItem instanceof AppView ?
                      stackView.currentItem.objectName : ""
        }

        Rectangle {
            id: appProfileToolbarGroup
            visible: stackView.currentItem instanceof AppView &&
                     StreamingPreferences.showPcProfileControls &&
                     toolBar.width >= window.appToolbarMinimumWidth
            width: Math.min(320,
                            Math.max(220,
                                     appProfileToolbarText.implicitWidth + 126))
            height: toolBar.height - 14
            x: Math.min(toolBar.width - width - window.appToolbarRightReserve,
                        Math.max(70,
                                 toolBar.width / 2 +
                                 appTitleMetrics.width / 2 +
                                 window.appToolbarTitleGap))
            anchors.verticalCenter: parent.verticalCenter
            radius: 6
            color: "#34405f"
            border.width: 1
            border.color: "#7081d8"

            RowLayout {
                anchors.fill: parent
                anchors.margins: 3
                spacing: 3

                Label {
                    text: qsTr("PROFILE")
                    color: "#c6cffd"
                    font.pointSize: 7
                    Layout.leftMargin: 5
                    Layout.preferredWidth: 46
                    Layout.fillHeight: true
                    verticalAlignment: Text.AlignVCenter
                }

                Button {
                    id: appProfileToolbarButton
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    focusPolicy: Qt.NoFocus
                    flat: true

                    contentItem: RowLayout {
                        spacing: 6

                        Label {
                            id: appProfileToolbarText
                            Layout.fillWidth: true
                            text: stackView.currentItem instanceof AppView ?
                                      stackView.currentItem.activeProfileName : ""
                            color: "white"
                            font.pointSize: 10
                            elide: Text.ElideRight
                            verticalAlignment: Text.AlignVCenter
                        }

                        Label {
                            text: "\u2026"
                            color: "#d0d0d0"
                            font.pointSize: 15
                            verticalAlignment: Text.AlignVCenter
                        }
                    }

                    background: Rectangle {
                        radius: 4
                        color: appProfileToolbarButton.down ? "#6374d2" :
                               (appProfileToolbarButton.hovered ? "#5364c2" :
                                                                  "transparent")
                    }

                    onClicked: stackView.currentItem.openProfilesDialog()

                    ToolTip.delay: 1000
                    ToolTip.timeout: 3000
                    ToolTip.visible: hovered
                    ToolTip.text: qsTr("Select streaming profile")
                }

                ToolButton {
                    id: appProfileSettingsToolbarButton
                    Layout.preferredWidth: 42
                    Layout.fillHeight: true
                    focusPolicy: Qt.NoFocus
                    icon.source: "qrc:/res/settings.svg"
                    icon.width: 29
                    icon.height: 29

                    background: Rectangle {
                        radius: 4
                        color: appProfileSettingsToolbarButton.down ? "#6374d2" :
                               (appProfileSettingsToolbarButton.hovered ? "#5364c2" :
                                                                          "transparent")
                    }

                    onClicked: stackView.currentItem.openActiveProfileEditor()

                    ToolTip.delay: 1000
                    ToolTip.timeout: 3000
                    ToolTip.visible: hovered
                    ToolTip.text: qsTr("Edit active streaming profile")
                }
            }
        }
    }

    ErrorMessageDialog {
        id: noHwDecoderDialog
        text: qsTr("No functioning hardware accelerated video decoder was detected by Moonlight. " +
                   "Your streaming performance may be severely degraded in this configuration.")
        helpText: qsTr("Click the Help button for more information on solving this problem.")
        helpUrl: "https://github.com/moonlight-stream/moonlight-docs/wiki/Fixing-Hardware-Decoding-Problems"
    }

    ErrorMessageDialog {
        id: xWaylandDialog
        text: qsTr("Hardware acceleration doesn't work on XWayland. Continuing on XWayland may result in poor streaming performance. " +
                   "Try running with QT_QPA_PLATFORM=wayland or switch to X11.")
        helpText: qsTr("Click the Help button for more information.")
        helpUrl: "https://github.com/moonlight-stream/moonlight-docs/wiki/Fixing-Hardware-Decoding-Problems"
    }

    NavigableMessageDialog {
        id: wow64Dialog
        standardButtons: Dialog.Ok | Dialog.Cancel
        text: qsTr("This version of Moonlight isn't optimized for your PC. Please download the '%1' version of Moonlight for the best streaming performance.").arg(SystemProperties.friendlyNativeArchName)
        onAccepted: {
            Qt.openUrlExternally("https://github.com/moonlight-stream/moonlight-qt/releases");
        }
    }

    ErrorMessageDialog {
        id: unmappedGamepadDialog
        property string unmappedGamepads : ""
        text: qsTr("Moonlight detected gamepads without a mapping:") + "\n" + unmappedGamepads
        helpTextSeparator: "\n\n"
        helpText: qsTr("Click the Help button for information on how to map your gamepads.")
        helpUrl: "https://github.com/moonlight-stream/moonlight-docs/wiki/Gamepad-Mapping"
    }

    NavigableDialog {
        id: startupRecoveryDialog
        property bool restartFailed: false
        title: qsTr("Safe Startup Recovery")
        modal: true
        onOpened: startupRecoveryDialog.restartFailed = false

        ColumnLayout {
            width: 520
            spacing: 12

            Label {
                Layout.fillWidth: true
                wrapMode: Text.Wrap
                text: UiStartupRecovery.warning.length > 0 &&
                      !UiStartupRecovery.recoveryActive &&
                      !UiStartupRecovery.safeUiActive ?
                    UiStartupRecovery.warning :
                    UiStartupRecovery.recoveryActive ?
                    qsTr("Moonlight recovered from a startup that did not finish with the saved GUI renderer. It is using Direct3D 11 for this launch. Your saved renderer preference is still %1.")
                        .arg(UiRendererManager.savedBackend === StreamingPreferences.UI_GRAPHICS_D3D12 ? qsTr("Direct3D 12") : qsTr("your previous choice")) :
                    qsTr("Moonlight was started with Safe Startup. It is using Direct3D 11 for this launch and has not changed your saved renderer preference.")
            }

            Label {
                Layout.fillWidth: true
                wrapMode: Text.Wrap
                text: UiStartupRecovery.statusMessage
                visible: UiStartupRecovery.statusMessage.length > 0
            }

            Label {
                Layout.fillWidth: true
                wrapMode: Text.Wrap
                color: "#ff8080"
                visible: startupRecoveryDialog.restartFailed ||
                         UiRendererManager.recoveryError.length > 0
                text: UiRendererManager.recoveryError.length > 0 ?
                          UiRendererManager.recoveryError :
                          qsTr("Moonlight could not start the requested renderer. Recovery remains active.")
            }
        }

        footer: DialogButtonBox {
            Button {
                visible: UiStartupRecovery.recoveryActive ||
                         (UiStartupRecovery.warning.length > 0 &&
                          UiStartupRecovery.effectiveBackend === StreamingPreferences.UI_GRAPHICS_D3D11)
                text: qsTr("Keep using Direct3D 11")
                DialogButtonBox.buttonRole: DialogButtonBox.AcceptRole
                onClicked: {
                    window.requestSettingsAccess(function() {
                        if (UiRendererManager.keepUsingD3D11()) {
                            startupRecoveryDialog.close()
                        } else {
                            window.showSettingsError(
                                UiRendererManager.recoveryError)
                        }
                    })
                }
            }
            Button {
                text: UiStartupRecovery.safeUiActive ?
                          qsTr("Return to saved renderer") :
                          qsTr("Retry saved renderer")
                DialogButtonBox.buttonRole: DialogButtonBox.AcceptRole
                onClicked: {
                    startupRecoveryDialog.restartFailed =
                        !UiRendererManager.retryPreferredBackend()
                }
            }
            Button {
                text: qsTr("Continue")
                DialogButtonBox.buttonRole: DialogButtonBox.RejectRole
                onClicked: startupRecoveryDialog.close()
            }
        }
    }

    NavigableDialog {
        id: softwareD3D12Dialog
        property string adapterName
        property bool restartFailed: false
        property string restartError: ""

        title: qsTr("Direct3D 12 Hardware Unavailable")
        modal: true

        onOpened: {
            restartFailed = false
            restartError = ""
            softwareRendererFallbackComboBox.forceActiveFocus(Qt.TabFocus)
        }

        ColumnLayout {
            width: 500
            spacing: 12

            Label {
                Layout.fillWidth: true
                wrapMode: Text.Wrap
                text: qsTr("Moonlight could not create a hardware Direct3D 12 device, so Qt is rendering the GUI with the software WARP adapter%1. This may cause poor performance.")
                    .arg(softwareD3D12Dialog.adapterName ?
                             " (" + softwareD3D12Dialog.adapterName + ")" : "")
            }

            Label {
                Layout.fillWidth: true
                wrapMode: Text.Wrap
                text: qsTr("Select a fallback renderer and restart, or continue with software Direct3D 12 for testing.")
            }

            AutoResizingComboBox {
                id: softwareRendererFallbackComboBox
                textRole: "text"
                model: ListModel {
                    ListElement {
                        text: qsTr("Direct3D 11 (modern flip model)")
                        backend: StreamingPreferences.UI_GRAPHICS_D3D11
                        swapchain: StreamingPreferences.UI_D3D11_FLIP
                    }
                    ListElement {
                        text: qsTr("Direct3D 11 (legacy swap chain)")
                        backend: StreamingPreferences.UI_GRAPHICS_D3D11
                        swapchain: StreamingPreferences.UI_D3D11_LEGACY
                    }
                    ListElement {
                        text: qsTr("OpenGL")
                        backend: StreamingPreferences.UI_GRAPHICS_OPENGL
                        swapchain: StreamingPreferences.UI_D3D11_FLIP
                    }
                    ListElement {
                        text: qsTr("Automatic (Qt default)")
                        backend: StreamingPreferences.UI_GRAPHICS_AUTOMATIC
                        swapchain: StreamingPreferences.UI_D3D11_FLIP
                    }
                }
            }

            Label {
                visible: softwareD3D12Dialog.restartFailed
                Layout.fillWidth: true
                wrapMode: Text.Wrap
                color: "#ff8080"
                text: softwareD3D12Dialog.restartError ?
                          softwareD3D12Dialog.restartError :
                          qsTr("Moonlight could not restart automatically. Change the renderer in Application Settings and restart manually.")
            }
        }

        footer: DialogButtonBox {
            Button {
                text: qsTr("Continue with WARP")
                DialogButtonBox.buttonRole: DialogButtonBox.RejectRole
                onClicked: softwareD3D12Dialog.close()
            }

            Button {
                text: qsTr("Apply and Restart")
                DialogButtonBox.buttonRole: DialogButtonBox.AcceptRole
                onClicked: {
                    var selected =
                        softwareRendererFallbackComboBox.model.get(
                            softwareRendererFallbackComboBox.currentIndex)
                    if (!UiRendererManager.restartWithGraphicsConfiguration(
                            selected.backend, selected.swapchain)) {
                        softwareD3D12Dialog.restartFailed = true
                        softwareD3D12Dialog.restartError =
                                StreamProfileManager.lastError ?
                                    StreamProfileManager.lastError :
                                    qsTr("Moonlight could not save the renderer settings or restart automatically.")
                    }
                }
            }
        }
    }

    // This dialog appears when quitting via keyboard or gamepad button
    NavigableMessageDialog {
        id: quitConfirmationDialog
        standardButtons: Dialog.Yes | Dialog.No
        text: qsTr("Are you sure you want to quit?")
        // For keyboard/gamepad navigation
        onAccepted: window.requestConfirmedQuit()
    }

    // HACK: This belongs in StreamSegue but keeping a dialog around after the parent
    // dies can trigger bugs in Qt 5.12 that cause the app to crash. For now, we will
    // host this dialog in a QML component that is never destroyed.
    //
    // To repro: Start a stream, cut the network connection to trigger the "Connection
    // terminated" dialog, wait until the app grid times out back to the PC grid, then
    // try to dismiss the dialog.
    ErrorMessageDialog {
        id: streamSegueErrorDialog

        property bool quitAfter: false

        onClosed: {
            if (quitAfter) {
                window.requestConfirmedQuit()
            }

            // StreamSegue assumes its dialog will be re-created each time we
            // start streaming, so fake it by wiping out the text each time.
            text = ""
        }
    }

    NavigableDialog {
        id: addPcDialog
        property string label: qsTr("Enter the IP address of your host PC:")

        standardButtons: Dialog.Ok | Dialog.Cancel

        onOpened: {
            // Force keyboard focus on the textbox so keyboard navigation works
            editText.forceActiveFocus()
        }

        onClosed: {
            editText.clear()
        }

        onAccepted: {
            if (editText.text) {
                ComputerManager.addNewHostManually(editText.text.trim())
            }
        }

        ColumnLayout {
            Label {
                text: addPcDialog.label
                font.bold: true
            }

            TextField {
                id: editText
                Layout.fillWidth: true
                focus: true

                Keys.onReturnPressed: {
                    addPcDialog.accept()
                }

                Keys.onEnterPressed: {
                    addPcDialog.accept()
                }
            }
        }
    }
}
