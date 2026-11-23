import QtQuick
import QtQuick.Controls
import QtQuick.Dialogs
import QtQuick.Layouts
import QtQuick.Window

import QGroundControl
import QGroundControl.Palette
import QGroundControl.Controls
import QGroundControl.FactControls
import QGroundControl.ScreenTools
import QGroundControl.FlightDisplay
import QGroundControl.FlightMap          // 提供 QGCAttitudeWidget / QGCCompassWidget
import QGroundControl.UTMSP

/// @brief Native QML top level window
ApplicationWindow {
    id:             mainWindow
    visible:        true

    ///`_utmsp*`：UTMSP空域协议的触发标记变量，预留信号开关，当前代码没有写赋值逻辑，预留扩展
    property bool   _utmspSendActTrigger
    property bool   _utmspStartTelemetry

    ///**生命周期：组件创建完成时（窗口加载完毕执行一次）**
    ///调用 `firstRunPromptManager.nextPrompt()` → 弹出首次启动引导弹窗
    Component.onCompleted: {
        firstRunPromptManager.nextPrompt()
    }

    ///保存窗口状态（窗口大小、位置、是否最大化），下次打开自动恢复窗口位置
    MainWindowSavedState {
        window: mainWindow
    }

    QtObject {   ///`QtObject`：纯逻辑对象，不渲染任何界面，只存变量 + 函数
        id: firstRunPromptManager   ///首次启动弹窗管理器

        property var currentDialog:     null
        property var rgPromptIds:       QGroundControl.corePlugin.firstRunPromptsToShow()   ///从 QGC 核心插件拿到**需要展示的首次弹窗 ID 列表**
        property int nextPromptIdIndex: 0

        function clearNextPromptSignal() {   ///`clearNextPromptSignal()`：解绑 closed 信号，防止关闭窗口时弹窗回调乱触发（关闭流程里调用）
            if (currentDialog) {
                currentDialog.closed.disconnect(nextPrompt)
            }
        }

        function nextPrompt() {   ///`nextPrompt()`：循环创建弹窗
            if (nextPromptIdIndex < rgPromptIds.length) {
                var component = Qt.createComponent(QGroundControl.corePlugin.firstRunPromptResource(rgPromptIds[nextPromptIdIndex]));   ///`Qt.createComponent()`：动态加载弹窗 qml;`firstRunPromptManager.clearNextPromptSignal()` 清理信号，避免内存 / 回调异常
                currentDialog = component.createObject(mainWindow)   ///`createObject(mainWindow)`：把弹窗挂载到主窗口
                currentDialog.closed.connect(nextPrompt)   ///`currentDialog.closed.connect(nextPrompt)`：**信号绑定**：当前弹窗关闭后，自动调用 nextPrompt 弹出下一个
                currentDialog.open()
                nextPromptIdIndex++
            } else {
                currentDialog = null
                showPreFlightChecklistIfNeeded()   ///所有引导弹窗跑完之后，调用 `showPreFlightChecklistIfNeeded()` 信号，唤起飞前检查清单
            }
        }
    }

    readonly property real      _topBottomMargins:          ScreenTools.defaultFontPixelHeight * 0.5   ///`_topBottomMargins`：全局上下边距，基于字体高度自适应

    QtObject {
        id: globals   ///全局只读变量、全局工具对象(封装的全局快捷访问对象，**所有自定义 UI 都依赖它读取无人机状态**)

        readonly property var       activeVehicle:                  QGroundControl.multiVehicleManager.activeVehicle   ///`activeVehicle`：当前选中的无人机（多机模式下，活动载具），**你右侧遥测、经纬度、角速度全部读这个对象**
        readonly property real      defaultTextHeight:              ScreenTools.defaultFontPixelHeight
        readonly property real      defaultTextWidth:               ScreenTools.defaultFontPixelWidth
        readonly property var       planMasterControllerFlyView:    flyView.planController   ///`planController`：航线规划控制器（任务、航点、任务脏标记 dirty）
        readonly property var       guidedControllerFlyView:        flyView.guidedController   ///`guidedController`：引导模式控制器！！重点：起飞、降落、返航、紧急停止 `confirmAction` 全部来自这个对象

        property int                validationErrorCount:           0   ///`validationErrorCount`：参数校验错误计数，视图切换函数`allowViewSwitch` 判断依据
        property bool               commingFromRIDIndicator:        false   ///`commingFromRIDIndicator`：RID 远程 ID 标识页面跳转标记，预留
    }

    QGCPalette { id: qgcPal; colorGroupEnabled: true }   ///QGC 调色板，统一主题颜色，工具抽屉、状态栏用它取窗口 / 工具栏颜色。

    //-------------------------------------------------------------------------
    //-- Actions

    ///信号定义（signal）
    signal armVehicleRequest   ///上锁
    signal forceArmVehicleRequest   ///强制上锁
    signal disarmVehicleRequest   ///解锁
    signal vtolTransitionToFwdFlightRequest   ///垂起模式
    signal vtolTransitionToMRFlightRequest   ///固定翼模式
    signal showPreFlightChecklistIfNeeded   ///飞前检查清单信号

    //-------------------------------------------------------------------------
    //-- Global Scope Functions

    ///全局函数块（主窗口工具函数，所有子 UI 都可以调用 mainWindow.xxx ())

    ///作用：**切换页面之前校验是否允许跳转**
    function allowViewSwitch(previousValidationErrorCount = 0) {
        if (mainWindow.activeFocusControl instanceof FactTextField) {   ///如果当前焦点在参数输入框 FactTextField
            mainWindow.activeFocusControl._onEditingFinished()   ///先触发编辑结束（保存参数输入）
        }
        return globals.validationErrorCount <= previousValidationErrorCount   ///判断校验错误数量，错误太多返回 false，拦截跳转
    }

    ///showPlanView /showFlyView 视图切换
    ///航线规划视图
    function showPlanView() {
        flyView.visible = false
        planView.visible = true
    }
    ///飞行视图（地图、实时遥测）
    function showFlyView() {
        flyView.visible = true
        planView.visible = false
    }

    ///showTool /showAnalyzeTool/showVehicleConfig /showSettingsTool 工具抽屉打开
    function showTool(toolTitle, toolSource, toolIcon) {   ///`showTool` 统一入口：设置标题、qml 源文件、图标，把抽屉 visible 打开
        toolDrawer.backIcon     = flyView.visible ? "/qmlimages/PaperPlane.svg" : "/qmlimages/Plan.svg"   ///`toolDrawer`：侧边抽屉容器（Loader 加载对应页面）
        toolDrawer.toolTitle    = toolTitle
        toolDrawer.toolSource   = toolSource
        toolDrawer.toolIcon     = toolIcon
        toolDrawer.visible      = true
    }

    function showAnalyzeTool() {   ///【分析工具】页面
        showTool(qsTr("Analyze Tools"), "qrc:/qml/QGroundControl/AnalyzeView/AnalyzeView.qml", "/qmlimages/Analyze.svg")
    }

    function showVehicleConfig() {   ///【无人机配置】页面
        showTool(qsTr("Vehicle Configuration"), "qrc:/qml/QGroundControl/VehicleSetup/SetupView.qml", "/qmlimages/Gears.svg")
    }

    function showVehicleConfigParametersPage() {   ///【地面站配置】页面
        showVehicleConfig()
        toolDrawerLoader.item.showParametersPanel()
    }

    function showKnownVehicleComponentConfigPage(knownVehicleComponent) {
        showVehicleConfig()
        let vehicleComponent = globals.activeVehicle.autopilotPlugin.findKnownVehicleComponent(knownVehicleComponent)
        if (vehicleComponent) {
            toolDrawerLoader.item.showVehicleComponentPanel(vehicleComponent)
        }
    }

    function showSettingsTool(settingsPage = "") {   ///【地面站配置】页面
        showTool(qsTr("Application Settings"), "qrc:/qml/QGroundControl/Controls/AppSettings.qml", "/res/QGCLogoWhite")
        if (settingsPage !== "") {
            toolDrawerLoader.item.showSettingsPage(settingsPage)
        }
    }

    //-------------------------------------------------------------------------
    //-- Global simple message dialog

    ///showMessageDialog 弹窗封装(封装通用弹窗，关闭检查（未保存任务、参数写入、在线载具）时大量调用这个弹窗)
    function showMessageDialog(dialogTitle, dialogText, buttons = Dialog.Ok, acceptFunction = null, closeFunction = null) {
        simpleMessageDialogComponent.createObject(mainWindow, { title: dialogTitle, text: dialogText, buttons: buttons, acceptFunction: acceptFunction, closeFunction: closeFunction }).open()
    }

    function _showMessageDialog(dialogTitle, dialogText) {
        showMessageDialog(dialogTitle, dialogText)
    }

    ///Component 是弹窗模板
    Component {
        id: simpleMessageDialogComponent
        QGCSimpleMessageDialog { }
    }

    property bool _forceClose: false

    function finishCloseProcess() {
        _forceClose = true
        firstRunPromptManager.clearNextPromptSignal()
        QGroundControl.linkManager.shutdown()
        QGroundControl.videoManager.stopVideo();
        mainWindow.close()
    }

    readonly property int _skipUnsavedMissionCheckMask: 0x01
    readonly property int _skipPendingParameterWritesCheckMask: 0x02
    readonly property int _skipActiveConnectionsCheckMask: 0x04
    property int _closeChecksToSkip: 0

    function performCloseChecks() {   ///performCloseChecks 依次检查3项全部通过 → `finishCloseProcess()`：关闭链路、停止视频流、解绑弹窗信号、关闭窗口
        if (!(_closeChecksToSkip & _skipUnsavedMissionCheckMask) && !checkForUnsavedMission()) {
            return false
        }
        if (!(_closeChecksToSkip & _skipPendingParameterWritesCheckMask) && !checkForPendingParameterWrites()) {
            return false
        }
        if (!(_closeChecksToSkip & _skipActiveConnectionsCheckMask) && !checkForActiveConnections()) {
            return false
        }
        finishCloseProcess()
        return true
    }

    property string closeDialogTitle: qsTr("Close %1").arg(QGroundControl.appName)

    function checkForUnsavedMission() {
        if (planView._planMasterController.dirty) {   ///① 任务是否修改未保存：`planView._planMasterController.dirty` 任务脏标记
            showMessageDialog(closeDialogTitle,
                              qsTr("You have a mission edit in progress which has not been saved/sent. If you close you will lose changes. Are you sure you want to close?"),
                              Dialog.Yes | Dialog.No,
                              function() { _closeChecksToSkip |= _skipUnsavedMissionCheckMask; performCloseChecks() })
            return false
        } else {
            return true
        }
    }

    function checkForPendingParameterWrites() {
        for (var index=0; index<QGroundControl.multiVehicleManager.vehicles.count; index++) {   ///任意一项不满足：弹出 Yes/No 弹窗；点 Yes：标记 mask 跳过该项检查，再次调用 performCloseChecks
            if (QGroundControl.multiVehicleManager.vehicles.get(index).parameterManager.pendingWrites) {   ///② 是否有正在下发中的参数
                mainWindow.showMessageDialog(closeDialogTitle,
                    qsTr("You have pending parameter updates to a vehicle. If you close you will lose changes. Are you sure you want to close?"),
                    Dialog.Yes | Dialog.No,
                    function() { _closeChecksToSkip |= _skipPendingParameterWritesCheckMask; performCloseChecks() })
                return false
            }
        }
        return true
    }

    function checkForActiveConnections() {
        if (QGroundControl.multiVehicleManager.activeVehicle) {   ///③ 是否还有连接的无人机 activeVehicle
                qsTr("There are still active connections to vehicles. Are you sure you want to exit?"),
                Dialog.Yes | Dialog.No,
                function() { _closeChecksToSkip |= _skipActiveConnectionsCheckMask; performCloseChecks() }
            return false
        } else {
            return true
        }
    }

    onClosing: (close) => {   ///`onClosing`：Qt 窗口原生关闭事件回调，拦截关闭，交给我们的校验逻辑；`_forceClose` 标记用来跳过校验，防止循环弹窗
        if (!_forceClose) {
            _closeChecksToSkip = 0
            close.accepted = performCloseChecks()
        }
    }

    ///背景、两大主视图
    background: Rectangle {   ///background：窗口底色
        anchors.fill:   parent
        color:          QGroundControl.globalPalette.window
    }

    FlyView {
        id:                     flyView
        anchors.fill:           parent
        // ====================【修改 A】为自定义顶部导航栏让位 ====================
        // 原 QGC 左上角的 FlyViewToolStrip（起飞/降落/返航等）与 MapScale（地图比例）
        // 都锚定在 FlightDisplay 顶部，会被自定义导航栏(topdaohanglan)盖住。
        // 把整个 FlyView 下移一个导航栏高度后，这些组件回到导航栏下方的"原来位置"，
        // 不再被遮挡；地图底部仍贴住窗口底边。
        // ====================【修改 A 结束】=====================================
        anchors.topMargin:      gcs.topBarHeight
        utmspSendActTrigger:    _utmspSendActTrigger

    }

    PlanView {
        id:             planView
        anchors.fill:   parent
        visible:        false
    }

// ============================================================================
// ===================【自定义布局叠加层】=================================
// ============================================================================
//    Item {
//        id: gcs
//        anchors.fill: parent
//        visible: !planView.visible
    Item {
            id: gcs
            anchors.fill: parent
            visible: !planView.visible

            // ====================【修改 A】导航栏高度统一变量 ====================
            // 上方 flyView.anchors.topMargin 与本导航栏高度共用该值，
            // 窗口缩放时两者始终一致，不会出现"栏变高/让位不够"的错位。
            readonly property real topBarHeight: width / 25
            // ====================【修改 A 结束】===================================

        property bool showToolbar1: true
        property bool showToolbar2: true

//        property bool allChecked: {
//            let allSel = true
//            for(let i=0; i<droneModel.count; i++){
//                if(!droneModel.get(i).selected){
//                    allSel = false
//                    break
//                }
//            }
//            return allSel
//        }
            // ====================【本次修改：遥测格式化与多机全选状态管理】====================
            // 不再通过属性绑定中的 for 循环自动计算 allChecked。
            // 原写法无法可靠监听 ListModel 每一项 selected 角色的变化，
            // 现改为：每次点击条目或全选框后，主动重新计算全选状态。
            property bool allChecked: false

            // 【本次修改】经纬度格式化：
            // 未连接飞控、坐标无效或数值异常时显示“----”，避免显示 NaN 或无效的 0,0。
            function formatCoordinate(vehicle, longitude) {
                if (!vehicle || !vehicle.coordinate.isValid) {
                    return "----"
                }

                var value = longitude ? vehicle.coordinate.longitude
                                      : vehicle.coordinate.latitude
                return isFinite(value) ? value.toFixed(6) : "----"
            }

            // 【本次修改】Fact 数值格式化：
            // 飞控未连接或 Fact 尚未收到有效数据时显示“--”。
            function formatFactValue(fact, decimals, unit) {
                if (!fact || fact.rawValue === null || fact.rawValue === undefined) {
                    return "--"
                }

                var value = Number(fact.rawValue)
                return isFinite(value) ? value.toFixed(decimals) + unit : "--"
            }

            // 【本次修改】根据所有条目的 selected 状态重新计算全选框状态。
            // 条目数量为 0 时，全选框保持未选中。
            function updateAllChecked() {
                var allSelected = droneModel.count > 0

                for (var i = 0; i < droneModel.count; i++) {
                    if (!droneModel.get(i).selected) {
                        allSelected = false
                        break
                    }
                }

                allChecked = allSelected
            }

            // 【本次修改】单个条目的唯一写入口。
            // 使用 setProperty 更新 ListModel 角色，确保界面收到模型变更通知。
            function setDroneSelected(index, selected) {
                droneModel.setProperty(index, "selected", selected)
                updateAllChecked()
            }

            // 【本次修改】全选框的唯一写入口。
            // 批量更新后统一计算一次全选状态，不在各复选框之间反复回写。
            function setAllDronesSelected(selected) {
                for (var i = 0; i < droneModel.count; i++) {
                    droneModel.setProperty(i, "selected", selected)
                }

                updateAllChecked()
            }

            // 【本次修改】初始化时根据 droneModel 的初始值设置全选框。
            // 当前五项初始均为 selected:true，因此启动后全选框会打钩。
            Component.onCompleted: updateAllChecked()
            // ====================【本次修改结束】==========================================

//顶部导引栏
        Rectangle{
            id:topdaohanglan
            anchors.left:parent.left
            anchors.right:parent.right
            anchors.top:parent.top
//            height: gcs.width/25
            height: gcs.topBarHeight
            width: gcs.width
            color: "blue"
            opacity: 0.7
            visible: true

        //"地面站管理平台"图标+标题
            Rectangle{
                anchors.left:topdaohanglan.left
                anchors.leftMargin: 2
                anchors.verticalCenter:  topdaohanglan.verticalCenter
                height: topdaohanglan.height*0.7
                width: topdaohanglan.width/8
                color: "transparent"
                RowLayout{
                    anchors.centerIn: parent
                    id:tubiao
                    spacing: 5
                    Image {
                        id: gcsImage
                        source: "file:///D:/Qt_work/qml000/icon/gcs.svg"
                        Layout.alignment: Qt.AlignVCenter
                        fillMode: Image.PreserveAspectFit
                        Layout.preferredWidth:tubiao.width*0.3
                        Layout.preferredHeight:tubiao.width*0.3
                        clip:true
                    }
                    Text {
                        id: biaoti
                        text: qsTr("地面站管理平台")
                        color:"white"
                        font.pixelSize: 18
                        font.bold: true
                        elide: Text.ElideRight
                    }
                }
            }

        //5个界面的切界按键
            RowLayout{
                id:qieye
                x:gcs.width*0.2
                width: gcs.width*0.5
                anchors.verticalCenter: topdaohanglan.verticalCenter
                Button{
                    id:dimianzhanpeizhi
                    checkable: true
                    autoExclusive: true
                    contentItem:Item{
                        anchors.fill: parent
                        RowLayout{
                            anchors.centerIn: parent
                            Image{
                                source: "file:///D:/Qt_work/qml000/icon/ground.svg"
                                fillMode: Image.PreserveAspectFit
                                Layout.preferredWidth:dimianzhanpeizhi.width*0.15
                                Layout.preferredHeight:dimianzhanpeizhi.width*0.15
                                clip:true
                            }
                            Text{
                                Layout.fillWidth: true
                                text: "地面站配置"
                                color: "white"
                                font.bold: true
                                font.pixelSize:15
                                elide: Text.ElideRight
                            }
                        }
                    }
                    background: Rectangle{
                        anchors.fill: parent
                        color:dimianzhanpeizhi.clicked? "white":"transparent"
                        opacity: dimianzhanpeizhi.hovered?0.5:0
                    }
                    Layout.fillWidth: true
                    // 替代 QGC 原 Application Settings 入口
                    onClicked: { if (mainWindow.allowViewSwitch()) mainWindow.showSettingsTool() }
                }
                Button{
                    id:wurenjipeizhi
                    checkable: true
                    autoExclusive: true
                    contentItem:Item{
                        anchors.fill: parent
                        RowLayout{
                            anchors.centerIn: parent
                            Image{
                                source: "file:///D:/Qt_work/qml000/icon/UAS.svg"
                                fillMode: Image.PreserveAspectFit
                                Layout.preferredWidth:wurenjipeizhi.width*0.15
                                Layout.preferredHeight:wurenjipeizhi.width*0.15
                                clip:true
                            }
                            Text{
                                Layout.fillWidth: true
                                text: "无人机配置"
                                color: "white"
                                font.bold: true
                                font.pixelSize:15
                                elide: Text.ElideRight
                            }
                        }
                    }
                    background: Rectangle{
                        anchors.fill: parent
                        color:wurenjipeizhi.clicked? "white":"transparent"
                        opacity: wurenjipeizhi.hovered?0.5:0
                    }
                    Layout.fillWidth: true
                    // 替代 QGC 原 Vehicle Configuration 入口
                    onClicked: { if (mainWindow.allowViewSwitch()) mainWindow.showVehicleConfig() }
                }
                Button{
                    id:hangxianguihua
                    checkable: true
                    autoExclusive: true
                    contentItem:Item{
                        anchors.fill: parent
                        RowLayout{
                            anchors.centerIn: parent
                            Image{
                                source: "file:///D:/Qt_work/qml000/icon/hangxianguihua.svg"
                                fillMode: Image.PreserveAspectFit
                                Layout.preferredWidth:hangxianguihua.width*0.2
                                Layout.preferredHeight:hangxianguihua.width*0.2
                                clip:true
                            }
                            Text{
                                Layout.fillWidth: true
                                text: "航线规划"
                                color: "white"
                                font.bold: true
                                font.pixelSize:15
                                elide: Text.ElideRight
                            }
                        }
                    }
                    background: Rectangle{
                        anchors.fill: parent
                        color:hangxianguihua.clicked? "white":"transparent"
                        opacity: hangxianguihua.hovered?0.5:0
                    }
                    Layout.fillWidth: true
                    // 替代 QGC 原 Plan Flight 入口；点击后叠加层自动隐藏
                    onClicked: { if (mainWindow.allowViewSwitch()) mainWindow.showPlanView() }
                }
                Button{
                    id:feiqianyanzheng
                    checkable: true
                    autoExclusive: true
                    contentItem:Item{
                        anchors.fill: parent
                        RowLayout{
                            anchors.centerIn: parent
                            Image{
                                source: "file:///D:/Qt_work/qml000/icon/yanzheng.svg"
                                fillMode: Image.PreserveAspectFit
                                Layout.preferredWidth:feiqianyanzheng.width*0.15
                                Layout.preferredHeight:feiqianyanzheng.width*0.15
                                clip:true
                            }
                            Text{
                                Layout.fillWidth: true
                                text: "飞前验证"
                                color: "white"
                                font.bold: true
                                font.pixelSize:15
                                elide: Text.ElideRight
                            }
                        }
                    }
                    background: Rectangle{
                        anchors.fill: parent
                        color:feiqianyanzheng.clicked? "white":"transparent"
                        opacity: feiqianyanzheng.hovered?0.5:0
                    }
                    Layout.fillWidth: true
                    // 对应 QGC 飞前检查清单信号
                    onClicked: { mainWindow.showPreFlightChecklistIfNeeded() }
                }
                Button{
                    id:fenxigongju
                    checkable: true
                    autoExclusive: true
                    contentItem:Item{
                        anchors.fill: parent
                        RowLayout{
                            anchors.centerIn: parent
                            Image{
                                source: "file:///D:/Qt_work/qml000/icon/fenxi.svg"
                                fillMode: Image.PreserveAspectFit
                                Layout.preferredWidth:fenxigongju.width*0.15
                                Layout.preferredHeight:fenxigongju.width*0.15
                                clip:true
                            }
                            Text{
                                Layout.fillWidth: true
                                text: "分析工具"
                                color: "white"
                                font.bold: true
                                font.pixelSize:15
                                elide: Text.ElideRight
                            }
                        }
                    }
                    background: Rectangle{
                        anchors.fill: parent
                        color:fenxigongju.clicked? "white":"transparent"
                        opacity: fenxigongju.hovered?0.5:0
                    }
                    Layout.fillWidth: true
                    // 替代 QGC 原 Analyze Tools 入口（常显，不依赖高级模式）
                    onClicked: { if (mainWindow.allowViewSwitch()) mainWindow.showAnalyzeTool() }
                }
            }

        //4个功能设置
            RowLayout{
                x:gcs.width*0.75
                width: gcs.width*0.15
                anchors.verticalCenter: topdaohanglan.verticalCenter
                Button{
                    id:cion1
                    checkable: true
                    autoExclusive: true
                    icon.source: "file:///D:/GCS LOGE/svg/cion1lingdang.svg"
                    icon.color: "white"
                    background: Rectangle{
                        anchors.fill: parent
                        color:cion1.clicked? "white":"transparent"
                        opacity: cion1.hovered?0.5:0
                    }
                    Layout.fillWidth: true
                    // 通知/告警：对应 QGC criticalVehicleMessagePopup + FlyView 告警指示器
                }
                Button{
                    id:cion2
                    checkable: true
                    autoExclusive: true
                    icon.source: "file:///D:/GCS LOGE/svg/cion2weixing.svg"
                    icon.color: "white"
                    background: Rectangle{
                        anchors.fill: parent
                        color:cion2.clicked? "white":"transparent"
                        opacity: cion2.hovered?0.5:0
                    }
                    Layout.fillWidth: true
                    // 卫星/GPS：对应 QGC FlyView GPS 状态指示器
                }
                Button{
                    id:cion3
                    checkable: true
                    autoExclusive: true
                    icon.source: "file:///D:/GCS LOGE/svg/cion3hangxian.svg"
                    icon.color: "white"
                    background: Rectangle{
                        anchors.fill: parent
                        color:cion3.clicked? "white":"transparent"
                        opacity: cion3.hovered?0.5:0
                    }
                    Layout.fillWidth: true
                    // 航线：对应 QGC FlyView 任务状态指示器
                }
                Button{
                    id:cion4
                    checkable: true
                    autoExclusive: true
                    icon.source: "file:///D:/GCS LOGE/svg/cion4jilu.svg"
                    icon.color: "white"
                    background: Rectangle{
                        anchors.fill: parent
                        color:cion4.clicked? "white":"transparent"
                        opacity: cion4.hovered?0.5:0
                    }
                    Layout.fillWidth: true
                    // 记录：对应 QGC 日志下载 (Analyze Tools 内)
                }
            }
        //退出程序按钮
            Button{
                id: closeCX
                anchors.right:topdaohanglan.right
                anchors.verticalCenter: topdaohanglan.verticalCenter
                height: topdaohanglan.height*0.5
                width: topdaohanglan.width*0.07
                checkable: true
                contentItem:Item{
                    anchors.fill: parent
                    RowLayout{
                        anchors.centerIn: parent
                        Image{
                            source: "file:///D:/Qt_work/qml000/icon/guanji.svg"
                            fillMode: Image.PreserveAspectFit
                            Layout.preferredWidth:closeCX.width*0.2
                            Layout.preferredHeight:closeCX.width*0.2
                            clip:true
                        }
                        Text{
                            Layout.fillWidth: true
                            text: "关闭程序"
                            color: "white"
                            font.pixelSize: 15
                            font.bold: true
                        }
                    }
                }
                background: Rectangle{
                    anchors.fill: parent
                    color:closeCX.clicked? "white":"transparent"
                    opacity: closeCX.hovered?0.5:0
                }
                // 替代 QGC 原 closeButton（全屏时）+ 窗口 onClosing 退出检查流程
                onClicked: { mainWindow.performCloseChecks() }
            }
        }

//定位按键
        Button{
            id:dingwei
            anchors.top: topdaohanglan.bottom
            anchors.horizontalCenter: parent.horizontalCenter
            width: gcs.width*0.025
            height: dingwei.width
            checkable: true
            icon.source: "file:///D:/GCS LOGE/svg/dingwei.svg"
            background: Rectangle{
                anchors.fill: parent
                color:dingwei.pressed ? "white":"blue";
                opacity: dingwei.hovered?0.5:0.7
            }   // 背景保持原样

            // ====================【修改 C】实现"定位/地图回中" ====================
            // 原理与 QGC 原生回中完全相同：
            //   CenterMapDropButton.qml:228 → map.center = globals.activeVehicle.coordinate
            // flyView._mapControl 即 FlyViewMap（FlightMap → QtLocation Map），center 可写。
            onClicked: {
                if (globals.activeVehicle && globals.activeVehicle.coordinate.isValid) {
                    // 有载具且坐标有效：地图中心移动到载具当前位置
                    flyView._mapControl.center = globals.activeVehicle.coordinate
                } else {
                    // 未连接载具/坐标无效：回到 QGC 记录的默认飞行地图位置
                    flyView._mapControl.center = QGroundControl.flightMapPosition
                }
            }
            // ====================【修改 C 结束】===================================
        }

//上方左侧显示栏（位置）
        RowLayout{
            id:zuo
            anchors.top: topdaohanglan.bottom
            anchors.topMargin: 13
            anchors.right: dingwei.left
            anchors.rightMargin: 25
            spacing: 15
            Rectangle{
                id:zuo1; width: 125; height: 25; color: "blue"; opacity: 0.5
                border.width: 0.5; border.color: "cyan"
                Text {
//                    text: qsTr("目标经度：") + (globals.activeVehicle ? globals.activeVehicle.coordinate.longitude.toFixed(6) : "----")
                    // 【本次修改】zuo1：显示当前活动飞控的 GPS 经度，保留 6 位小数。
                    text: qsTr("目标经度：") + gcs.formatCoordinate(globals.activeVehicle, true)
                    color: "white";font.bold: true
                    anchors.verticalCenter: parent.verticalCenter; anchors.left: parent.left; anchors.leftMargin: 5
                }
            }
            Rectangle{
                id:zuo2; width: 125; height: 25; color: "blue"; opacity: 0.5
                border.width: 0.5; border.color: "cyan"
                Text {
//                    text: qsTr("目标维度：") + (globals.activeVehicle ? globals.activeVehicle.coordinate.latitude.toFixed(6) : "----")
                    // 【本次修改】zuo2：显示当前活动飞控的 GPS 纬度，保留 6 位小数。
                    text: qsTr("目标维度：") + gcs.formatCoordinate(globals.activeVehicle, false)
                    color: "white";font.bold: true
                    anchors.verticalCenter: parent.verticalCenter; anchors.left: parent.left; anchors.leftMargin: 5
                }
            }
            Rectangle{
                id:zuo3; width: 125; height: 25; color: "blue"; opacity: 0.5
                border.width: 0.5; border.color: "cyan"
                Text {
//                    text: qsTr("目标高度：") + (globals.activeVehicle ? globals.activeVehicle.altitudeRelative.rawValue.toFixed(1) + " m" : "----")
                    // 【本次修改】zuo3：显示飞控相对高度，单位为米。
                    text: qsTr("目标高度：") +gcs.formatFactValue(globals.activeVehicle ? globals.activeVehicle.altitudeRelative : null,1, " m")
                    color: "white";font.bold: true
                    anchors.verticalCenter: parent.verticalCenter; anchors.left: parent.left; anchors.leftMargin: 5
                }
            }
        }

//上方右侧显示栏（角速度）
        RowLayout{
            id:you
            anchors.top: topdaohanglan.bottom
            anchors.topMargin: 13
            anchors.left: dingwei.right
            anchors.leftMargin: 25
            spacing: 15
            Rectangle{
                id:you1; width: 125; height: 25; color: "blue"; opacity: 0.5
                border.width: 0.5; border.color: "cyan"
                Text {
//                    text: qsTr("俯仰角速度：") + (globals.activeVehicle && globals.activeVehicle.pitchRate ? globals.activeVehicle.pitchRate.rawValue.toFixed(2) + " °/s" : "--")
                    // 【本次修改】you1：显示机体俯仰角速度，QGC Fact 已转换为 deg/s。
                    text: qsTr("俯仰角速度：") +gcs.formatFactValue(globals.activeVehicle ? globals.activeVehicle.pitchRate : null,2, " °/s")
                    color: "white";font.bold: true
                    anchors.verticalCenter: parent.verticalCenter; anchors.left: parent.left; anchors.leftMargin: 5
                }
            }
            Rectangle{
                id:you2; width: 125; height: 25; color: "blue"; opacity: 0.5
                border.width: 0.5; border.color: "cyan"
                Text {
//                    text: qsTr("滚转角速度：") + (globals.activeVehicle && globals.activeVehicle.rollRate ? globals.activeVehicle.rollRate.rawValue.toFixed(2) + " °/s" : "--")
                    // 【本次修改】you2：显示机体滚转角速度，QGC Fact 已转换为 deg/s。
                    text: qsTr("滚转角速度：") +gcs.formatFactValue(globals.activeVehicle ? globals.activeVehicle.rollRate : null,2, " °/s")
                    color: "white";font.bold: true
                    anchors.verticalCenter: parent.verticalCenter; anchors.left: parent.left; anchors.leftMargin: 5
                }
            }
            Rectangle{
                id:you3; width: 125; height: 25; color: "blue"; opacity: 0.5
                border.width: 0.5; border.color: "cyan"
                Text {
//                    text: qsTr("方位角速度：") + (globals.activeVehicle && globals.activeVehicle.yawRate ? globals.activeVehicle.yawRate.rawValue.toFixed(2) + " °/s" : "--")
                    // 【本次修改】you3：显示机体偏航/方位角速度，QGC Fact 已转换为 deg/s。
                    text: qsTr("方位角速度：") +gcs.formatFactValue(globals.activeVehicle ? globals.activeVehicle.yawRate : null,2, " °/s")
                    color: "white";font.bold: true
                    anchors.verticalCenter: parent.verticalCenter; anchors.left: parent.left; anchors.leftMargin: 5
                }
            }
        }


//左侧工具栏
        ColumnLayout{
            id:lefttool
            width: parent.width/30
            height: parent.height*0.3
            anchors.left: parent.left
            y:parent.height*0.3
            visible: showToolbar1
            Behavior on x { NumberAnimation { duration: 200; easing.type: Easing.OutCubic } }
            x: showToolbar1 ? 0 : -lefttool.width
            Button{
                id:lefttool1; checkable: true; autoExclusive: true
                contentItem:Item{ anchors.fill: parent
                    ColumnLayout{ anchors.centerIn: parent
                        Image{ source: "file:///D:/Qt_work/qml000/icon/jiangluosan.svg"; fillMode: Image.PreserveAspectFit; Layout.preferredWidth:lefttool1.width*0.6; Layout.preferredHeight:lefttool1.width*0.6; clip:true }
                        Text{ Layout.fillWidth: true; text: "不起飞 \n 开伞"; color: "white" }
                    }
                }
                background: Rectangle{ anchors.fill: parent; color:lefttool1.pressed ? "white":"blue"; opacity: lefttool1.hovered?0.5:0.7 }
                Layout.fillWidth: true; Layout.fillHeight: true
                // 开伞：QGC 无对应功能，建议走 MavlinkAction / sendMavCommand
            }
            Button{
                id:lefttool2; checkable: true; autoExclusive: true
                contentItem:Item{ anchors.fill: parent
                    ColumnLayout{ anchors.centerIn: parent
                        Image{ source: "file:///D:/Qt_work/qml000/icon/guanji.svg"; fillMode: Image.PreserveAspectFit; Layout.preferredWidth:lefttool2.width*0.6; Layout.preferredHeight:lefttool2.width*0.6; clip:true }
                        Text{ Layout.fillWidth: true; text: "只关机 \n不开伞"; color: "white" }
                    }
                }
                background: Rectangle{ anchors.fill: parent; color:lefttool2.pressed ? "white":"blue"; opacity: lefttool2.hovered?0.5:0.7 }
                Layout.fillWidth: true; Layout.fillHeight: true
                // 关机 ≈ QGC actionDisarm 解锁
                onClicked: { var gc = globals.guidedControllerFlyView; gc.confirmAction(gc.actionDisarm) }
            }
            Button{
                id:lefttool3; checkable: true; autoExclusive: true
                contentItem:Item{ anchors.fill: parent
                    ColumnLayout{ anchors.centerIn: parent
                        Image{ source: "file:///D:/Qt_work/qml000/icon/ceju.svg"; fillMode: Image.PreserveAspectFit; Layout.preferredWidth:lefttool3.width*0.6; Layout.preferredHeight:lefttool3.width*0.6; clip:true }
                        Text{ Layout.fillWidth: true; text: "测距"; color: "white" }
                    }
                }
                background: Rectangle{ anchors.fill: parent; color:lefttool3.pressed ? "white":"blue"; opacity: lefttool3.hovered?0.5:0.7 }
                Layout.fillWidth: true; Layout.fillHeight: true
                // 测距 ≈ QGC 地图测距工具
            }
        }


        Button{
            id:button1
            width: lefttool.width/2; height: lefttool.width/2
            anchors.verticalCenter:lefttool.verticalCenter
            x: lefttool.visible?lefttool.x + lefttool.width:0
            Behavior on x { NumberAnimation { duration:200; easing.type: Easing.OutCubic } }
            checkable: true
            icon.source: "file:///D:/Qt_work/qml000/icon/leftarrow1.svg"
            background: Rectangle{
                anchors.fill: parent
                color:{
                    if (button1.pressed) {
                        return "white"}
                    else if (button1.hovered) {
                        return "blue"}
                    else {
                        return "blue"}
                }
                opacity:{
                    if (button1.pressed) {
                        return 0.5}
                    else if(button1.hovered) {
                        return 0.5}
                    else {
                        return 0.7 }
                }
            }
            onClicked: {
                console.log("click")
                showToolbar1 = !showToolbar1 }
        }


//右侧显示栏（多机列表）
        Rectangle{
            id:rightToolbarcol
            width: gcs.width / 5
            height: gcs.height / 1.7
            anchors.right:parent.right
            anchors.margins: 25
            anchors.verticalCenter: button2.verticalCenter
            color:"slategray"
            border.width: 1.5
            border.color: "blue"
            visible: showToolbar2
            Behavior on x { NumberAnimation { duration: 200; easing.type: Easing.OutCubic } }
            x: showToolbar2 ? 0 : -rightToolbarcol.width
            // 多机列表：数据源可替换为 QGroundControl.multiVehicleManager.vehicles
            // 字段映射：idStr→vehicle.id, relH→vehicle.altitudeRelative.rawValue,
            // absH→vehicle.altitudeAMSL.rawValue, airSpeed→vehicle.airSpeed.rawValue,
            // groundSpeed→vehicle.groundSpeed.rawValue, battery→vehicle.batteries

            Rectangle {
                id:righttop
                anchors.top:parent.top
                height: 30
                width: parent.width
                color: "#2178dd"
                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin:5; anchors.rightMargin:15
                    spacing: 8
                    Image {
                        source: "file:///D:/GCS LOGE/svg//duojiliebiao.svg"
                        Layout.alignment: Qt.AlignVCenter
                        fillMode: Image.PreserveAspectFit
                        Layout.preferredWidth:righttop.height*0.7
                        Layout.preferredHeight:righttop.height*0.7
                        clip:true
                    }
                    Text { text: "多机列表"; color: "white"; font.pixelSize:18; font.bold: true; Layout.alignment: Qt.AlignVCenter }
                    Item{ Layout.fillWidth:true }
                    CheckBox {
                        // 【本次修改】补充 id，修复自定义 indicator 中 checkAllBox 未定义的问题。
                        id: checkAllBox

                        text: qsTr("全选")

                        // 【本次修改】全选框只反映 gcs.allChecked，不再通过 onCheckedChanged 回写模型。
                        checked: gcs.allChecked

                        // 【本次修改】点击是批量修改模型的唯一时机：
                        // 当前已全选 -> 全部取消；当前未全选（包括只选了一部分）-> 全部选中。
                        onClicked: {
                            gcs.setAllDronesSelected(!gcs.allChecked)
                        }

                        indicator: Rectangle {
                            implicitWidth: 20
                            implicitHeight: 20
                            x: checkAllBox.leftPadding
                            y: parent.height / 2 - height / 2
                            radius: 10
                            border.color: "lightslategray"

                            // 【本次修改】勾选颜色直接跟随全选框状态。
                            color: checkAllBox.checked ? "#42A5F5" : "transparent"

                            Text {
                                text: "√"
                                color: "black"
                                font.pixelSize: 18
                                x: parent.implicitWidth / 2 - width / 2
                                y: parent.implicitHeight / 2 - height / 2
                                visible: checkAllBox.checked
                            }
                        }
                    }
                }
            }

            ListModel {
                id: droneModel
                ListElement { idStr: "001"; selected: true }
                ListElement { idStr: "002"; selected: true }
                ListElement { idStr: "003"; selected: true }
                ListElement { idStr: "004"; selected: true }
                ListElement { idStr: "005"; selected: true }
            }

            ColumnLayout {
                anchors.top:righttop.bottom
                anchors.bottom: parent.bottom
                anchors.left: parent.left
                anchors.right: parent.right

                ListView {
                    Layout.fillHeight: true
                    Layout.fillWidth: true
                    model: droneModel
                    delegate:Rectangle{
                        width: parent.width
                        height: (rightToolbarcol.height-righttop.height)/5
                        color:"#D01A3D8F"
                        border.color: "#1A3D8F"
//                        MouseArea {
//                            anchors.fill: parent; hoverEnabled: true
//                            onClicked: { model.selected = !model.selected }
//                        }
                        MouseArea {
                            anchors.fill: parent
                            hoverEnabled: true

                            // 【本次修改】点击整行也可以切换选中状态。
                            // 不再直接修改 model.selected，统一经过 setDroneSelected 更新全选状态。
                            onClicked: {
                                gcs.setDroneSelected(index, !model.selected)
                            }
                        }
                        ColumnLayout{
                            anchors.fill: parent
                            RowLayout{
                                Layout.fillWidth: true
//                                CheckBox {
//                                    checked: model.selected
//                                    onCheckedChanged: { if(model.selected !== checked){ model.selected = checked } }
//                                }
                                CheckBox {
                                    // 【本次修改】界面始终跟随模型中的 selected 角色。
                                    checked: model.selected

                                    // 【本次修改】只响应用户点击，不再使用 onCheckedChanged 回写模型。
                                    // 这样全选批量更新条目时不会再次触发条目的写入逻辑，避免相互覆盖。
                                    onClicked: {
                                        gcs.setDroneSelected(index, checked)
                                    }
                                }
                                Text{ text:"ID:"+idStr; color: "yellow" }
                                ColumnLayout{
                                    Layout.fillHeight: true
                                    Text{ text:"位置{x,y}"; color: "cyan" }
                                    ProgressBar {
                                        id:batterypercentage
                                        Layout.fillWidth: parent
                                        value:0.6; padding:2
                                        background: Rectangle { implicitWidth:batterypercentage.width; implicitHeight:8; color:"#E5E5E5"; radius:4 }
                                        contentItem: Item {
                                            Rectangle { width: batterypercentage.visualPosition * parent.width; height:parent.height; color:"#2196F3"; radius:3 }
                                        }
                                    }
                                }
                                Text{ text:"电量:    "; color: "yellow" }
                            }
                            GridLayout{
                                columns: 3; columnSpacing:40; rowSpacing:10
                                Text{text: "离家距离"}
                                Text{text: "相对高度"}
                                Text{text: "海拔高度"}
                                Text{text: "空速"}
                                Text{text: "地速"}
                            }
                        }
                    }
                }
            }
        }

        Button{
            id:button2
            width: button1.width; height: button1.height
            anchors.verticalCenter:button1.verticalCenter
            checkable: true
            icon.source: "file:///D:/GCS LOGE/svg/rightarrow2.svg"
            x: rightToolbarcol.visible?rightToolbarcol.x - button2.width : rightToolbarcol.x + rightToolbarcol.width
            Behavior on x { NumberAnimation { duration:200; easing.type: Easing.OutCubic } }
            background: Rectangle{
                anchors.fill: parent
                color:{ if (button2.pressed) return "white"; else if (button2.hovered) return "blue"; else return "blue" }
                opacity:{ if (button2.pressed) return 0.5; else if(button2.hovered) return 0.5; else return 0.7 }
            }
            onClicked: { showToolbar2 = !showToolbar2 }
        }


        // ====================【本次修改：底部遥测卡片数据同步】========================
        // 统一把 QGC Fact 的原始值换算成卡片显示文本。
        // key 与下方 Repeater model 中的 "key" 一一对应。
        // 说明：Fact 均在函数内读取，QML 会正常建立依赖，
        // activeVehicle 切换或 Fact 更新时卡片文本自动刷新。
        function telemetryValue(key) {
            var vehicle = globals.activeVehicle

            // 【本次修改】未连接飞控：统一显示占位符
            if (!vehicle) {
                switch (key) {
                case "flightTime":        return "--:--:--"
                case "distanceToHome":    return "---.-- m"
                case "airSpeed":          return "---.-- m/s"
                case "altitudeAMSL":      return "---.--"
                case "batteryVoltage":    return "---.--"
                case "gpsCount":          return "--"
                case "distanceToNextWP":  return "--- m"
                case "groundSpeed":       return "---.-- m/s"
                case "altitudeAboveTerr": return "---.-- m"
                case "climbRate":         return "---.-- m/s"
                default:                  return "--"
                }
            }

            switch (key) {
            case "flightTime":
                // 【本次修改】“开伞降落”无 QGC 对应数据，改用飞行计时 flightTime，
                // 原始单位为秒，格式化成 HH:MM:SS
                return gcs.formatDuration(vehicle.flightTime)

            case "distanceToHome":
                // 【本次修改】载具到 Home 点的水平距离，单位 m
                return gcs.formatNumber(vehicle.distanceToHome, 1, " m")

            case "airSpeed":
                // 【本次修改】空速，单位 m/s
                return gcs.formatNumber(vehicle.airSpeed, 1, " m/s")

            case "altitudeAMSL":
                // 【本次修改】海拔高度，原卡片未带单位，保持原样
                return gcs.formatNumber(vehicle.altitudeAMSL, 1, "")

            case "batteryVoltage":
                // 【本次修改】QGC 5.0.8 电池是列表 batteries，
                // 读取 count 可让电池组新增/移除时也刷新卡片
                if (vehicle.batteries.count > 0) {
                    return gcs.formatNumber(vehicle.batteries.get(0).voltage, 1, "")
                }
                return "---.--"

            case "gpsCount":
                // 【本次修改】GPS 卫星数，整数显示
                return gcs.formatNumber(vehicle.gps.count, 0, "")

            case "distanceToNextWP":
                // 【本次修改】到下一个航点的距离，整数米
                return gcs.formatNumber(vehicle.distanceToNextWP, 0, " m")

            case "groundSpeed":
                // 【本次修改】地速，单位 m/s
                return gcs.formatNumber(vehicle.groundSpeed, 1, " m/s")

            case "altitudeAboveTerr":
                // 【本次修改】对地高度，来自地形查询；无地形数据时为 NaN，会显示占位符
                return gcs.formatNumber(vehicle.altitudeAboveTerr, 1, " m")

            case "climbRate":
                // 【本次修改】爬升率，单位 m/s
                return gcs.formatNumber(vehicle.climbRate, 1, " m/s")

            default:
                return "--"
            }
        }

        // 【本次修改】Fact -> 数值文本；Fact 不存在、NaN、Infinity 时返回占位符
        function formatNumber(fact, decimals, unit) {
            if (!fact || fact.rawValue === null || fact.rawValue === undefined) {
                return "---" + unit
            }

            var value = Number(fact.rawValue)
            return isFinite(value) ? value.toFixed(decimals) + unit : "---" + unit
        }

        // 【本次修改】秒 -> HH:MM:SS，flightTime 使用
        function formatDuration(fact) {
            if (!fact || fact.rawValue === null || fact.rawValue === undefined) {
                return "--:--:--"
            }

            var total = Number(fact.rawValue)
            if (!isFinite(total) || total < 0) {
                return "--:--:--"
            }

            total = Math.floor(total)
            var h = Math.floor(total / 3600)
            var m = Math.floor((total % 3600) / 60)
            var s = total % 60

            return (h < 10 ? "0" + h : "" + h) + ":"
                 + (m < 10 ? "0" + m : "" + m) + ":"
                 + (s < 10 ? "0" + s : "" + s)
        }
        // ====================【本次修改结束】==========================================

//底部任务栏
        Rectangle{
            id:bottomToolbarcol
            height: gcs.height*0.2
            width: gcs.width*0.9
            visible: true
            color: "#801A3D8F"
            anchors.bottom: parent.bottom
            anchors.horizontalCenter: parent.horizontalCenter

            //底部左边工具栏
            GridLayout{
                id:leftTool
                width: bottomToolbarcol.width * 0.35
                columns: 5
                rowSpacing:15
                anchors.left: bottomToolbarcol.left
                anchors.leftMargin: 15
                anchors.bottom: bottomToolbarcol.bottom
                anchors.bottomMargin: 15
                Repeater {
                    Layout.fillWidth: true
                    model: [
                        { "text": "起飞", "icon": "file:///D:/Qt_work/qml000/icon/qifei.svg"},
                        { "text": "降落", "icon": "file:///D:/Qt_work/qml000/icon/jiangluo.svg"},
                        { "text": "巡航", "icon": "file:///D:/Qt_work/qml000/icon/xvnhang.svg"},
                        { "text": "返航", "icon": "file:///D:/Qt_work/qml000/icon/fanhang.svg"},
                        { "text": "开伞\n降落", "icon": "file:///D:/Qt_work/qml000/icon/jiangluosan.svg"},
                        { "text": "定量\n爬升", "icon": "file:///D:/Qt_work/qml000/icon/pasheng.svg"},
                        { "text": "定量\n下降", "icon": "file:///D:/Qt_work/qml000/icon/xiajiang.svg"},
                        { "text": "高度\n调节", "icon": "file:///D:/Qt_work/qml000/icon/hight.svg"},
                        { "text": "动力\n关车", "icon": "file:///D:/Qt_work/qml000/icon/guanji.svg"},
                        { "text": "取消\n关车", "icon": "file:///D:/Qt_work/qml000/icon/quxiaocolse.svg"}
                    ]
                    Button {
                        id: bottombutton
                        Layout.preferredWidth: (bottomToolbarcol.width*0.4 - 6)*0.15
                        Layout.preferredHeight: (bottomToolbarcol.height*0.6 - 45)/1.5
                        checkable: true

                        // ====================【修改 2】与左上角原生按钮状态关联 ====================
                        // 左上角原生按钮（FlyViewToolStrip）：
                        //   起飞 GuidedActionTakeoff.qml：actionID=actionTakeoff，enabled=showTakeoff
                        //   返航 GuidedActionRTL.qml    ：actionID=actionRTL，   enabled=showRTL
                        // 这里让底部自定义按钮同步原生按钮的可用状态：
                        //   原生起飞不可用时（如未解锁/已在空中），底部"起飞"同样置灰；
                        //   原生返航不可用时，底部"返航"同样置灰。其余按钮不受影响。
                        enabled: index === 0 ? globals.guidedControllerFlyView.showTakeoff
                               : index === 3 ? globals.guidedControllerFlyView.showRTL
                               : true
                        // ====================【修改 2 结束】========================================

                        contentItem:Item{
                            anchors.fill: parent
                            RowLayout{
                                anchors.centerIn: parent
                                Image{ source: modelData.icon; fillMode: Image.PreserveAspectFit; Layout.preferredWidth:parent.width*0.5; Layout.preferredHeight:parent.width*0.5; clip:true }
                                Text{ Layout.fillWidth: true; text: modelData.text; color: "white"; font.pixelSize: 15; font.bold: true }
                            }
                        }
                        background: Rectangle{ anchors.fill: parent; radius: 4; color:bottombutton.pressed? "white":"blue"; opacity: bottombutton.hovered? 0.5:1 }

                        onClicked: {
                            var gc = globals.guidedControllerFlyView
                            if (!globals.activeVehicle) return
                            // ====================【修改 2】与左上角原生按钮动作关联 ====================
                            // 底部按钮与左上角原生 ToolStrip 按钮调用完全同源的接口：
                            //   index 0 起飞 → confirmAction(actionTakeoff) ≡ GuidedActionTakeoff
                            //   index 3 返航 → confirmAction(actionRTL)     ≡ GuidedActionRTL
                            // confirmAction 会弹出 QGC 原生 GuidedActionConfirm 确认滑块，
                            // 滑动确认后才真正下发 MAVLink 指令，与点左上角按钮效果一致。
                            switch (index) {
                            case 0: gc.confirmAction(gc.actionTakeoff);        break // 起飞 ≡ 左上角原生起飞按钮
                            case 1: gc.confirmAction(gc.actionLand);           break
                            case 3: gc.confirmAction(gc.actionRTL);            break // 返航 ≡ 左上角原生返航按钮
                            case 8: gc.confirmAction(gc.actionEmergencyStop);  break
                            default: break
                            }
                            // ====================【修改 2 结束】========================================
                        }
                    }
                }
            }

            // ===== 底部中间仪表盘：QGC 真实仪表（替代原空 Rectangle 占位）=====
            // ====================【修改 3】双仪表盘平均分布、不重叠 ====================
            // 布局思路：中间空白区 = 左侧按钮组 leftTool 与右侧数值卡片
            // buttomrighttoll 之间的区域，把它作为一个独立容器：
            //   · 姿态仪放在容器【左半区】水平中心（width*0.25）
            //   · 罗盘  放在容器【右半区】水平中心（width*0.75）
            //   · 表盘直径 gaugeSize 同时受容器高度和半宽约束，
            //     两表盘圆心间距恒为 width/2 > gaugeSize，保证任何窗口尺寸下都不重叠
            Item {
                id: yibiaopan
                anchors.left:           leftTool.right        // 左边界：避开左侧按钮组
                anchors.leftMargin:     20
                anchors.right:          buttomrighttoll.left  // 右边界：避开右侧数值卡片
                anchors.rightMargin:    20
                anchors.top:            parent.top
                anchors.bottom:         parent.bottom

                // 表盘直径：不超出容器高度，且不超过半区宽度（预留 40px 间隙）
                property real gaugeSize: Math.max(40, Math.min(height - 16, width / 2 - 40))

                // 姿态仪（人工地平仪+俯仰，内部读取 vehicle.roll/pitch）
                QGCAttitudeWidget {
                    id:             shuipoingyi
                    size:           yibiaopan.gaugeSize
                    vehicle:        globals.activeVehicle
                    showPitch:      true
                    x:              parent.width * 0.25 - size / 2  // 【修改 3】左半区水平居中
                    anchors.verticalCenter: parent.verticalCenter
                }
                // 航向罗盘（内部读取 vehicle.heading）
                QGCCompassWidget {
                    id:             hangxiangjiao
                    size:           yibiaopan.gaugeSize
                    vehicle:        globals.activeVehicle
                    x:              parent.width * 0.75 - size / 2  // 【修改 3】右半区水平居中
                    anchors.verticalCenter: parent.verticalCenter
                }
            }
            // ====================【修改 3 结束】=======================================


            //底部右边工具栏（遥测数值卡片）
            GridLayout{
                id:buttomrighttoll
                width: leftTool.width
                height: leftTool.height
                columns: 5
                rowSpacing:15
                anchors.right: bottomToolbarcol.right
                anchors.rightMargin: 15
                anchors.bottom: bottomToolbarcol.bottom
                anchors.bottomMargin: 15
                Repeater{
                    Layout.fillWidth: true

                    // 【本次修改】原 model 中 "value" 是静态字符串，卡片永远显示 0.0 / ---.--；
                    // 现改为 "key"，具体数值交给 gcs.telemetryValue(key) 实时读取飞控数据。
                    model: [
                        { "text": "开伞降落",   "key": "flightTime" },
                        { "text": "距原点距离", "key": "distanceToHome" },
                        { "text": "空速",       "key": "airSpeed" },
                        { "text": "海拔高度",   "key": "altitudeAMSL" },
                        { "text": "电池电压",   "key": "batteryVoltage" },
                        { "text": "GPS星数",    "key": "gpsCount" },
                        { "text": "距航点距离", "key": "distanceToNextWP" },
                        { "text": "地速",       "key": "groundSpeed" },
                        { "text": "对地高度",   "key": "altitudeAboveTerr" },
                        { "text": "爬升率",     "key": "climbRate" }
                    ]

                    Rectangle {
                        Layout.fillWidth: true
                        Layout.preferredHeight: (buttomrighttoll.height - 8) / 2
                        color: "#0a1929"
                        border.color: "#4a9eff"
                        border.width: 2
                        radius: 6
                        clip: true

                        ColumnLayout {
                            anchors.fill: parent
                            spacing: 0

                            Rectangle {
                                Layout.fillWidth: true
                                Layout.preferredHeight: parent.height * 0.4
                                color: "#1976D2"
                                Text {
                                    anchors.centerIn: parent
                                    text: modelData.text
                                    color: "white"
                                    font.pixelSize: 14
                                    font.bold: true
                                }
                            }

                            Rectangle {
                                Layout.fillWidth: true
                                Layout.fillHeight: true
                                color: "#000000"

                                Text {
                                    anchors.centerIn: parent

                                    // 【本次修改】关键改动：数值不再取 modelData.value，
                                    // 改为实时读取飞控 Fact（无飞控时由函数内部返回占位符）
                                    text: gcs.telemetryValue(modelData.key)
                                    color: "white"
                                    font.pixelSize: 15
                                    font.bold: true
                                }
                            }
                        }
                    }
                }
            }
        }
    }
// ============================================================================
// ===================【自定义布局叠加层 结束】=================================
// ============================================================================

    footer: LogReplayStatusBar {   ///窗口底部状态栏，日志回放条，设置里控制显隐。
        visible: QGroundControl.settingsManager.flyViewSettings.showLogReplayStatusBar.rawValue
    }

    MessageDialog {
        id:                 showTouchAreasNotification   ///调试触摸区域弹窗
        title:              qsTr("Debug Touch Areas")
        text:               qsTr("Touch Area display toggled")
        buttons:            MessageDialog.Ok
    }

    MessageDialog {
        id:                 advancedModeOnConfirmation   ///高级模式开启,修改 `QGroundControl.corePlugin.showAdvancedUI`
        title:              qsTr("Advanced Mode")
        text:               QGroundControl.corePlugin.showAdvancedUIMessage
        buttons:            MessageDialog.Yes | MessageDialog.No
        onButtonClicked: function (button, role) {
            if (button === MessageDialog.Yes) {
                QGroundControl.corePlugin.showAdvancedUI = true
            }
        }
    }

    MessageDialog {
        id:                 advancedModeOffConfirmation   ///关闭确认弹窗,修改 `QGroundControl.corePlugin.showAdvancedUI`
        title:              qsTr("Advanced Mode")
        text:               qsTr("Turn off Advanced Mode?")
        buttons:            MessageDialog.Yes | MessageDialog.No
        onButtonClicked: function (button, role) {
            if (button === MessageDialog.Yes) {
                QGroundControl.corePlugin.showAdvancedUI = false
            }
        }
    }

    // ========================================================================
    // 下方 showToolSelectDialog() 保留为空桩：FlyViewToolBar.qml 第 71 行
    // 的菜单按钮仍会调用它，保留函数签名可避免运行时报错。
    // ========================================================================
    function showToolSelectDialog() {
        // 空桩：原主菜单已移除，导航请使用自定义顶部导航栏
    }

    //-------------------------------------------------------------------------
    //-- 工具抽屉（配置/分析/设置面板容器，自定义按钮依赖它打开页面）

    Rectangle {
        id:             toolDrawer   ///toolDrawer 工具抽屉容器（侧边弹出面板）
        anchors.fill:   parent
        visible:        false
        color:          qgcPal.window

        property var backIcon
        property string toolTitle
        property alias toolSource:  toolDrawerLoader.source
        property var toolIcon

        onVisibleChanged: {
            if (!toolDrawer.visible) {
                toolDrawerLoader.source = ""
            }
        }

        DeadMouseArea { anchors.fill: parent }   ///`DeadMouseArea`：点击空白区域不穿透到底层 FlyView

        Rectangle {
            id:             toolDrawerToolbar
            anchors.left:   parent.left
            anchors.right:  parent.right
            anchors.top:    parent.top
            height:         ScreenTools.toolbarHeight
            color:          qgcPal.toolbarBackground

            RowLayout {
                id:                 toolDrawerToolbarLayout
                anchors.leftMargin: ScreenTools.defaultFontPixelWidth
                anchors.left:       parent.left
                anchors.top:        parent.top
                anchors.bottom:     parent.bottom
                spacing:            ScreenTools.defaultFontPixelWidth

                QGCLabel { font.pointSize: ScreenTools.largeFontPointSize; text: "<" }

                QGCLabel {
                    id:             toolbarDrawerText
                    text:           qsTr("Exit") + " " + toolDrawer.toolTitle
                    font.pointSize: ScreenTools.largeFontPointSize
                }
            }

            QGCMouseArea {
                anchors.fill: toolDrawerToolbarLayout
                onClicked: { if (mainWindow.allowViewSwitch()) toolDrawer.visible = false }
            }
        }

        Loader {   ///动态加载 qml 页面（设置页、设备配置页、分析页）
            id:             toolDrawerLoader
            anchors.left:   parent.left
            anchors.right:  parent.right
            anchors.top:    toolDrawerToolbar.bottom
            anchors.bottom: parent.bottom

            Connections {   ///监听加载出来页面的 `popout` 信号，页面弹出时自动关闭抽屉
                target:                 toolDrawerLoader.item
                ignoreUnknownSignals:   true
                onPopout:               toolDrawer.visible = false
            }
        }
    }

    //-------------------------------------------------------------------------
    //-- Critical Vehicle Message Popup

    ///飞行器严重错误弹窗
    function showCriticalVehicleMessage(message) {
        closeIndicatorDrawer()   ///先关掉指示器抽屉
        if (criticalVehicleMessagePopup.visible || QGroundControl.videoManager.fullScreen) {   ///弹窗已经开着 / 正在全屏视频：不新开弹窗，标记“还有更多错误”
            criticalVehicleMessagePopup.additionalCriticalMessagesReceived = true
        } else {   ///弹窗未打开：设置消息并弹出
            criticalVehicleMessagePopup.criticalVehicleMessage      = message
            criticalVehicleMessagePopup.additionalCriticalMessagesReceived = false
            criticalVehicleMessagePopup.open()
        }
    }

    Popup {
        id:                 criticalVehicleMessagePopup
        y:                  ScreenTools.toolbarHeight + ScreenTools.defaultFontPixelHeight
        x:                  Math.round((mainWindow.width - width) * 0.5)
        width:              mainWindow.width  * 0.55
        height:             criticalVehicleMessageText.contentHeight + ScreenTools.defaultFontPixelHeight * 2
        modal:              false
        focus:              true

        property alias  criticalVehicleMessage:             criticalVehicleMessageText.text
        property bool   additionalCriticalMessagesReceived: false

        background: Rectangle {
            anchors.fill:   parent
            color:          qgcPal.alertBackground
            radius:         ScreenTools.defaultFontPixelHeight * 0.5
            border.color:   qgcPal.alertBorder
            border.width:   2

            Rectangle {
                anchors.horizontalCenter:   parent.horizontalCenter
                anchors.top:                parent.top
                anchors.topMargin:          -(height / 2)
                color:                      qgcPal.alertBackground
                radius:                     ScreenTools.defaultFontPixelHeight * 0.25
                border.color:               qgcPal.alertBorder
                border.width:               1
                width:                      vehicleWarningLabel.contentWidth + _margins
                height:                     vehicleWarningLabel.contentHeight + _margins

                property real _margins: ScreenTools.defaultFontPixelHeight * 0.25

                QGCLabel {
                    id:                 vehicleWarningLabel
                    anchors.centerIn:   parent
                    text:               qsTr("Vehicle Error")
                    font.pointSize:     ScreenTools.smallFontPointSize
                    color:              qgcPal.alertText
                }
            }

            Rectangle {
                id:                         additionalErrorsIndicator
                anchors.horizontalCenter:   parent.horizontalCenter
                anchors.bottom:             parent.bottom
                anchors.bottomMargin:       -(height / 2)
                color:                      qgcPal.alertBackground
                radius:                     ScreenTools.defaultFontPixelHeight * 0.25
                border.color:               qgcPal.alertBorder
                border.width:               1
                width:                      additionalErrorsLabel.contentWidth + _margins
                height:                     additionalErrorsLabel.contentHeight + _margins
                visible:                    criticalVehicleMessagePopup.additionalCriticalMessagesReceived

                property real _margins: ScreenTools.defaultFontPixelHeight * 0.25

                QGCLabel {   ///底部可选标签：`Additional errors received`（还有其他报错，当连续收到多条告警时出现）
                    id:                 additionalErrorsLabel
                    anchors.centerIn:   parent
                    text:               qsTr("Additional errors received")
                    font.pointSize:     ScreenTools.smallFontPointSize
                    color:              qgcPal.alertText
                }
            }
        }

        QGCLabel {
            id:                 criticalVehicleMessageText
            width:              criticalVehicleMessagePopup.width - ScreenTools.defaultFontPixelHeight
            anchors.centerIn:   parent
            wrapMode:           Text.WordWrap
            color:              qgcPal.alertText
            textFormat:         TextEdit.RichText
        }

        MouseArea {
            anchors.fill: parent
            onClicked: {
                criticalVehicleMessagePopup.close()
                if (criticalVehicleMessagePopup.additionalCriticalMessagesReceived) {
                    criticalVehicleMessagePopup.additionalCriticalMessagesReceived = false;
                    flyView.dropMainStatusIndicatorTool();   ///`flyView.dropMainStatusIndicatorTool()` 把状态指示器打开，让用户看剩余错误
                } else {
                    QGroundControl.multiVehicleManager.activeVehicle.resetErrorLevelMessages();   ///如果没有更多错误：`activeVehicle.resetErrorLevelMessages()` 清空飞行器错误标记
                }
            }
        }
    }

    //-------------------------------------------------------------------------
    //-- Indicator Drawer

    ///IndicatorDrawer 指示器抽屉面板(**点击状态栏图标弹出来的详情面板**（比如电池、GPS、模式、遥控器状态详情）)
    function showIndicatorDrawer(drawerComponent, indicatorItem) {
        indicatorDrawer.sourceComponent = drawerComponent
        indicatorDrawer.indicatorItem = indicatorItem
        indicatorDrawer.open()
    }

    function closeIndicatorDrawer() {
        indicatorDrawer.close()
    }

    Popup {
        id:             indicatorDrawer
        x:              calcXPosition()
        y:              ScreenTools.toolbarHeight + _margins
        leftInset:      0
        rightInset:     0
        topInset:       0
        bottomInset:    0
        padding:        _margins * 2
        visible:        false
        modal:          true
        focus:          true
        closePolicy:    Popup.CloseOnEscape | Popup.CloseOnPressOutside

        property var sourceComponent
        property var indicatorItem   ///`indicatorItem`：被点击的那个状态栏图标，用来计算弹窗居中对齐在图标上方

        property bool _expanded:    false
        property real _margins:     ScreenTools.defaultFontPixelHeight / 4

        function calcXPosition() {   ///`calcXPosition()`：自动计算 X 坐标，限制抽屉不超出窗口左右边界
            if (indicatorItem) {
                var xCenter = indicatorItem.mapToItem(mainWindow.contentItem, indicatorItem.width / 2, 0).x
                return Math.max(_margins, Math.min(xCenter - (contentItem.implicitWidth / 2), mainWindow.contentItem.width - contentItem.implicitWidth - _margins - (indicatorDrawer.padding * 2) - (ScreenTools.defaultFontPixelHeight / 2)))
            } else {
                return _margins
            }
        }

        onOpened: {
            _expanded                               = false;   ///支持展开：`_expanded` 标记，右上角 `>` 按钮展开详情
            indicatorDrawerLoader.sourceComponent   = indicatorDrawer.sourceComponent
        }
        onClosed: {
            _expanded                               = false
            indicatorItem                           = undefined
            indicatorDrawerLoader.sourceComponent   = undefined
        }

        background: Item {
            Rectangle {
                id:             backgroundRect
                anchors.fill:   parent
                color:          QGroundControl.globalPalette.window
                radius:         indicatorDrawer._margins
                opacity:        0.85
            }

            Rectangle {
                anchors.horizontalCenter:   backgroundRect.right
                anchors.verticalCenter:     backgroundRect.top
                width:                      ScreenTools.largeFontPixelHeight
                height:                     width
                radius:                     width / 2
                color:                      QGroundControl.globalPalette.button
                border.color:               QGroundControl.globalPalette.buttonText
                visible:                    indicatorDrawerLoader.item && indicatorDrawerLoader.item.showExpand && !indicatorDrawer._expanded

                QGCLabel {
                    anchors.centerIn:   parent
                    text:               ">"
                    color:              QGroundControl.globalPalette.buttonText
                }

                QGCMouseArea {
                    fillItem: parent
                    onClicked: indicatorDrawer._expanded = true
                }
            }
        }

        contentItem: QGCFlickable {   ///容器是 `QGCFlickable`，内容太长可以滚动
            id:             indicatorDrawerLoaderFlickable
            implicitWidth:  Math.min(mainWindow.contentItem.width - (2 * indicatorDrawer._margins) - (indicatorDrawer.padding * 2), indicatorDrawerLoader.width)
            implicitHeight: Math.min(mainWindow.contentItem.height - ScreenTools.toolbarHeight - (2 * indicatorDrawer._margins) - (indicatorDrawer.padding * 2), indicatorDrawerLoader.height)
            contentWidth:   indicatorDrawerLoader.width
            contentHeight:  indicatorDrawerLoader.height

            Loader {
                id: indicatorDrawerLoader

                Binding { target: indicatorDrawerLoader.item; property: "expanded"; value: indicatorDrawer._expanded }
                Binding { target: indicatorDrawerLoader.item; property: "drawer";   value: indicatorDrawer }
            }
        }
    }

    //-------------------------------------------------------------------------
    //-- Windowed Analyze Page

    ///Windowed Analyze Page 独立弹窗分析页面(作用：把分析页面（日志、航迹、频谱分析等）单独弹出一个独立顶层窗口，脱离主 QGC 界面)
    function createrWindowedAnalyzePage(title, source) {
        var windowedPage = windowedAnalyzePage.createObject(mainWindow)
        windowedPage.title = title
        windowedPage.source = source   ///传入 `source`：要加载的分析页面 QML
    }

    Component {
        id: windowedAnalyzePage

        Window {
            width:      ScreenTools.defaultFontPixelWidth  * 100
            height:     ScreenTools.defaultFontPixelHeight * 40
            visible:    true

            property alias source: loader.source

            Rectangle {
                color:          QGroundControl.globalPalette.window
                anchors.fill:   parent

                Loader {
                    id:             loader
                    anchors.fill:   parent
                    onLoaded:       item.popped = true
                }
            }

            onClosing: {
                visible = false
                source = ""
            }
        }
    }

    //-------------------------------------------------------------------------
    //-- UTMSP

    ///UTMSP 低空激活状态栏(UTMSP = UAS Traffic Management Service Provider，低空无人机空域管理 / 远程 ID、飞行激活审批模块：)
    Connections{
         target: activationbar
         function onActivationTriggered(value){   ///- `onActivationTriggered`：用户点击激活按钮时，把触发信号给到 `_utmspSendActTrigger`，后端发送空域激活请求
              _utmspSendActTrigger= value
         }
    }

    UTMSPActivationStatusBar{
         id:                         activationbar
         activationStartTimestamp:   UTMSPStateStorage.startTimeStamp
         activationApproval:         UTMSPStateStorage.showActivationTab && QGroundControl.utmspManager.utmspVehicle.vehicleActivation
         flightID:                   UTMSPStateStorage.flightID
         anchors.fill:               parent
    }
}

