import Quickshell
import Quickshell.Wayland
import QtQuick
import "."
import qs.core

Scope {
    id: root

    Component.onCompleted: AppState.configureProfile("flux-dial", "glass", "flux-dial")
    // 28px коридор (+ 16px gaps_out в Hyprland = 44px) под полуовальные куполы и дрейф ядра
    readonly property int edgePad: 40

    FluxStage {}
    AxisHubs {}

    component EdgePad: PanelWindow {
        implicitWidth: 1
        implicitHeight: 1
        exclusiveZone: root.edgePad
        exclusionMode: ExclusionMode.Normal
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.namespace: "qs-flux-pad"
        color: "transparent"
        mask: Region {}
    }

    EdgePad { anchors.top: true;    anchors.left: true; anchors.right: true }
    EdgePad { anchors.bottom: true; anchors.left: true; anchors.right: true }
    EdgePad { anchors.left: true;   anchors.top: true;  anchors.bottom: true }
    EdgePad { anchors.right: true;  anchors.top: true;  anchors.bottom: true }
}
