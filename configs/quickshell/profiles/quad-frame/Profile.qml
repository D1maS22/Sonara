import Quickshell
import Quickshell.Wayland
import QtQuick
import "."
import qs.core

Scope {
    id: root

    Component.onCompleted: AppState.configureProfile("quad-frame", "glass", "quad-frame")
    // 30px (видимая рама) + 4px (компенсация до 50px при gaps_out = 16 в hyprland.lua)
    readonly property int reservePx: 44

    AmbientWave {}
    GlassFrame {}
    CornerHubs {}

    component EdgePad: PanelWindow {
        implicitWidth: 1
        implicitHeight: 1
        exclusiveZone: root.reservePx
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.namespace: "qs-quad-pad"
        color: "transparent"
        mask: Region {}
    }

    EdgePad { anchors.top: true; anchors.left: true; anchors.right: true }
    EdgePad { anchors.bottom: true; anchors.left: true; anchors.right: true }
    EdgePad { anchors.left: true; anchors.top: true; anchors.bottom: true }
    EdgePad { anchors.right: true; anchors.top: true; anchors.bottom: true }
}
