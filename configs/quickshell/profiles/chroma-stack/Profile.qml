import Quickshell
import Quickshell.Wayland
import QtQuick
import "."
import qs.core

Scope {
    id: root

    Component.onCompleted: AppState.configureProfile("chroma-stack", "chroma-stack", "chroma-stack")

    // 34px резерв (+ 16px gaps_out = 50px): все 3 макета в покое не касаются окон и открывают Амби-Сферы
    readonly property int edgePad: 34

    DiagStage {}
    DiagHubs {}

    component EdgePad: PanelWindow {
        implicitWidth: 1
        implicitHeight: 1
        exclusiveZone: root.edgePad
        exclusionMode: ExclusionMode.Normal
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.namespace: "qs-chroma-pad"
        color: "transparent"
        mask: Region {}
    }

    EdgePad { anchors.top: true;    anchors.left: true; anchors.right: true }
    EdgePad { anchors.bottom: true; anchors.left: true; anchors.right: true }
    EdgePad { anchors.left: true;   anchors.top: true;  anchors.bottom: true }
    EdgePad { anchors.right: true;  anchors.top: true;  anchors.bottom: true }
}
