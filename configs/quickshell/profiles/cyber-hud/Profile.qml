import Quickshell
import Quickshell.Wayland
import QtQuick
import "."
import qs.core

Scope {
    id: root

    Component.onCompleted: AppState.configureProfile("cyber-hud", "neon", "")
    readonly property int pad: 22

    EdgeBar {}
    NeonFrame {}
    SideDrawer {}

    component EdgePad: PanelWindow {
        implicitWidth: 1
        implicitHeight: 1
        exclusiveZone: root.pad
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.namespace: "qs-pad"
        color: "transparent"
        mask: Region {}
    }

    EdgePad { anchors.top: true; anchors.left: true; anchors.right: true }
    EdgePad { anchors.bottom: true; anchors.left: true; anchors.right: true }
    EdgePad { anchors.left: true; anchors.top: true; anchors.bottom: true }
    EdgePad { anchors.right: true; anchors.top: true; anchors.bottom: true }
}
