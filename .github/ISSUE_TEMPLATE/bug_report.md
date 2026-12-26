---
name: Bug report
about: Report a bug or visual glitch in Sonara
title: "[Bug]: "
labels: bug
assignees: ""
---

### Description
A clear and concise description of what went wrong.

### Steps to Reproduce
1. Go to ...
2. Run / click ...
3. Observe ...

### System Information
* **Distro:** (e.g. Arch Linux)
* **GPU & Driver:** (e.g. AMD RX 6700 XT / NVIDIA RTX 3060 / Intel iGPU / Virtio VM)
* **Monitor(s) / Resolution / Scale:** (e.g. 1920x1080@144Hz, scale 1)
* **Active Profile:** (`chroma-stack` / `quad-frame` / `flux-dial` / `cyber-hud`)
* **AI Mode:** (Enabled / AI-Free)
* **Hyprland version:** (`hyprctl version | head -n 2`)
* **Quickshell version:** (`quickshell --version`)

### Diagnostics
Paste the output of:
```bash
sonaractl status
tail -n 40 /tmp/quickshell.log
```

### Screenshots / Recording
If this is a visual or layout issue, attach a screenshot or short clip.
