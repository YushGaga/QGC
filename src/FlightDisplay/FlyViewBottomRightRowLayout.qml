/****************************************************************************
 *
 * (c) 2009-2020 QGROUNDCONTROL PROJECT <http://www.qgroundcontrol.org>
 *
 * QGroundControl is licensed according to the terms in the file
 * COPYING.md in the root of the source code directory.
 *
 ****************************************************************************/

import QtQuick
import QtQuick.Layouts

import QGroundControl
import QGroundControl.Controls
import QGroundControl.FlightDisplay

RowLayout {
    TelemetryValuesBar {
        //隐藏QGC原本的遥测数值条（右下角数值卡片）
        visible:false
        Layout.alignment:       Qt.AlignBottom
        extraWidth:             instrumentPanel.extraValuesWidth
        settingsGroup:          factValueGrid.telemetryBarSettingsGroup
        specificVehicleForCard: null // Tracks active vehicle
    }

//    FlyViewInstrumentPanel {
//        id:                 instrumentPanel
//        Layout.alignment:   Qt.AlignBottom
//        visible:            QGroundControl.corePlugin.options.flyView.showInstrumentPanel && _showSingleVehicleUI
//    }
    FlyViewInstrumentPanel {
        id:                 instrumentPanel
        Layout.alignment:   Qt.AlignBottom
        // ====================【修改 B】隐藏 QGC 原生右下角仪表盘 ====================
        // 该仪表盘内容 = IntegratedCompassAttitude：
        //   罗盘(QGCCompassWidget) + 横滚姿态(roll) + 俯仰姿态(pitch)
        // 三项已全部在自定义底部中间的
        //   QGCAttitudeWidget(姿态仪，含 roll/pitch) + QGCCompassWidget(罗盘) 中呈现。
        // 故隐藏，避免同一信息重复显示。
        // 注意：只隐藏不删除 —— 上方 TelemetryValuesBar.extraWidth 仍绑定
        // instrumentPanel.extraValuesWidth，删除对象会报属性不存在错误。
        visible:            false   // 【修改 B】原为 QGroundControl.corePlugin.options.flyView.showInstrumentPanel && _showSingleVehicleUI
        // ====================【修改 B 结束】=======================================
    }
}
