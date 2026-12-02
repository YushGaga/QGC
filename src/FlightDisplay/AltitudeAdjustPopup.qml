import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

import QGroundControl
import QGroundControl.Controls
import QGroundControl.Palette
import QGroundControl.ScreenTools

Rectangle{
    id: heightPopup
    width:  ScreenTools.defaultFontPixelWidth * 26          // 弹窗宽度：26 个默认字体宽
    height: mainLayout.implicitHeight + _margins * 2        // 高度由内部布局撑开
    radius: ScreenTools.defaultFontPixelWidth / 3           // 圆角
    color:  qgcPal.window                                   // 背景使用 QGC 主题窗口色
    border.width: 1
    border.color: qgcPal.windowShade

    // ==================== 对外接口 ====================
    property real   currentAltitude: 0                      // 当前高度
    property string unitsLabel: "m"                         // 单位文字

    property real   _margins: ScreenTools.defaultFontPixelWidth / 2   // 内部通用边距

//    property real minAltitude: 0.0

    QGCPalette { id: qgcPal; colorGroupEnabled: parent.enabled }      // QGC 主题调色板

    // ==================== 内部布局 ====================
    Column {
        id: mainLayout
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top: parent.top
        anchors.topMargin: _margins
        width: parent.width - _margins * 2
        spacing: _margins

        // 标题：相对高度
        QGCLabel {
            Layout.fillWidth: true
            text: qsTr("相对高度")
            font.pointSize: ScreenTools.smallFontPointSize
            //font: popupziti.font
            horizontalAlignment: Text.AlignHCenter
        }

        // 当前高度显示行
        RowLayout {
            Layout.fillWidth: true
            spacing: ScreenTools.defaultFontPixelWidth / 3
            QGCLabel {
                text: qsTr("当前：")
                font.pointSize: ScreenTools.smallFontPointSize
                //font: popupziti.font

            }
            QGCLabel {
                text: heightPopup.currentAltitude.toFixed(1)             // 实时高度，保留 1 位小数
                font.pointSize: ScreenTools.largeFontPointSize
                font.bold: true
            }
            QGCLabel {
                text: heightPopup.unitsLabel
                font.pointSize: ScreenTools.smallFontPointSize
                //color: qgcPal.subtleText
            }
            Item { Layout.fillWidth: true }                  // 弹性占位，把内容靠左
        }

        // 分隔线
        Rectangle {
            Layout.fillWidth: true
            height: 1
            color: qgcPal.windowShade
        }

        // 目标高度输入行
        RowLayout {
            id:popupziti
            Layout.fillWidth: true
            spacing: ScreenTools.defaultFontPixelWidth / 2
            QGCLabel { text: qsTr("目标高度：") }
            QGCTextField {
                id: targetAltInput
                Layout.fillWidth: true
                showUnits: true                              // 内部显示单位
                unitsLabel: heightPopup.unitsLabel
                numericValuesOnly: true                      // 仅数字输入
//                placeholderText: qsTr("范围 %1 ~ %2").arg(heightPopup.minAltitude/*.toFixed(0)*/).arg(heightPopup.maxAltitude/*.toFixed(0)*/)
                onAccepted: heightPopup.confirm()            // 回车 = 确认
            }
        }

//        // 按钮行：取消 / 确认（右对齐）
//        RowLayout {
//            Layout.fillWidth: true
//            spacing: _margins
//            Item { Layout.fillWidth: true }                  // 左侧弹性占位，按钮靠右
//            QGCButton {
//                text: qsTr("取消")
//                onClicked: heightPopup.visible = false       // 取消：仅隐藏，不下发指令
//            }
//            QGCButton {
//                text: qsTr("确认")
//                primary: true                                // 主按钮高亮
//                onClicked: heightPopup.confirm()
//            }
//        }
    }

    // 重置输入状态：每次打开前调用
    function reset() {
        targetAltInput.text = ""                             // 清空输入框
        targetAltInput.clearValidationError()                // 清除上一次的校验错误
    }

    // 确认处理：校验 → 下发指令 → 隐藏
    function confirm() {
        var text = targetAltInput.text.trim()                // 取输入并去空格
        if (text === "") {                                   // 空值校验
            targetAltInput.showValidationError(qsTr("请输入目标高度"))
            targetAltInput.forceActiveFocus()
            return
        }
        var v = parseFloat(text)                             // 转数字
        if (isNaN(v)) {                                      // 非数字校验
            targetAltInput.showValidationError(qsTr("请输入有效数字"))
            targetAltInput.forceActiveFocus()
            return
        }
//        if (v < minAltitude || v > maxAltitude) {            // 范围校验
//            targetAltInput.showValidationError(qsTr("范围 %1 ~ %2 %3").arg(minAltitude).arg(maxAltitude).arg(unitsLabel))
//            targetAltInput.forceActiveFocus()
//            return
//        }
        targetAltInput.clearValidationError()                // 通过：清除错误提示
        // 通过 globals 访问 Controller，遵循 QGC 全局访问模式
        var gc = globals.guidedControllerFlyView
        if (gc) {
            gc.executeAction(gc.actionChangeAlt, undefined, v, false)
        }
        heightPopup.visible = false                          // 确认后自动隐藏
    }
}

