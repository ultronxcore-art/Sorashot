# SoraShot

A lightweight, native macOS screenshot, annotation, OCR, and scrolling-capture menu bar app built with Swift 6, AppKit, ScreenCaptureKit, Vision, CoreImage, and Accelerate.

## Features

- **Area & Window Capture**: Fast capture overlay with selectable **Capture Style** (`macOS Style (⌘⇧4)` or `Pixel Magnifier`), pixel dimensions, and a hex color picker (`C` to copy `#RRGGBB`).
- **Built-in Annotation Editor**: Rectangles, ellipses, arrows, freehand drawing, text, numbered step badges, mosaic/pixelate, blur, undo/redo, color presets, and stroke widths (`2px`, `4px`, `6px`).
- **OCR & Table Detection**: Extract plain text or structured tables (`Table Detected`) using Apple Vision, with one-click copy as Plain Text, Markdown Table, or TSV.
- **Long / Scrolling Screenshots**: Capture tall pages with manual scrolling or hands-free Auto Scroll, stitched automatically via Accelerate & CoreGraphics cross-correlation.
- **Always-on-Top Pin Window**: Float any capture or clipboard image above all Spaces with scroll-to-zoom (`20%–500%`), opacity control (`25%–100%`), OCR extraction, `⌘C` copy, `⌘S` save, `⌘0` reset, and quick hide/show (`⇧F3`).
- **Export Formats & Quick Capture**: Save as PNG, JPEG, TIFF, or PDF, or save a full-screen shot immediately with Quick Capture (`⇧F1` / `F1`).
- **Settings, Languages & Updates**: Rebind global hotkeys, toggle **Launch at Login**, check Screen Recording / Accessibility permissions, switch between English, Português, 简体中文, and Español, and check for updates via GitHub Releases.

## Screenshots

### Capture & Annotations
![Capture & Annotations](docs/screenshots/01-capture-annotations.png)

### OCR Text & Table Detection
![OCR Result](docs/screenshots/02-ocr-table.png)

### Long Screenshot
![Long Screenshot](docs/screenshots/03-long-screenshot.png)

### Pin Window & Settings
![Pin Window and Settings](docs/screenshots/04-pin-and-settings.png)

## Default Shortcuts

| Feature | Default Shortcut |
| --- | --- |
| Capture Area | `⌃⇧A` |
| Quick Capture (Save Screen) | `⇧F1` / `F1` |
| OCR Text / Table | `⌃⇧O` |
| Long Screenshot | `⌃⇧L` |
| Pin Clipboard Image | `⌃⇧P` |
| Hide / Show All Pins | `⇧F3` |
| Copy Hex Color (in overlay) | `C` |

## Requirements

- macOS 14.0 or later
- Screen Recording permission (required for capture & OCR)
- Accessibility permission (optional, required for Auto Scroll in Long Screenshot)

## Installation

Download `SoraShot.zip` from the [Latest Release](https://github.com/ultronxcore-art/Sorashot/releases/latest), unzip it, and move `SoraShot.app` to `/Applications`.

### First Launch (Gatekeeper & Permissions)

Because `SoraShot.app` is ad-hoc signed (not notarized with an Apple Developer ID), macOS Gatekeeper will block it the first time you open it:

1. Double-click **SoraShot.app** in `/Applications` and dismiss the Gatekeeper warning (**OK** / **Done**).
2. Open **System Settings → Privacy & Security**, scroll down to the **Security** section, and click **Open Anyway** next to the SoraShot message, then confirm **Open**.
   - Alternatively, you can remove the quarantine attribute in Terminal:
     ```zsh
     xattr -dr com.apple.quarantine /Applications/SoraShot.app
     ```
3. On first run, grant **Screen Recording** permission (**System Settings → Privacy & Security → Screen Recording**) so SoraShot can capture screens and run OCR, and optionally **Accessibility** for hands-free Auto Scroll in Long Screenshots. You can also check and open both panes from **SoraShot Settings → macOS Permissions**.

## Building from Source

Requires Xcode / Swift 6 toolchain on macOS 14+:

```zsh
./build_app.sh
```

This builds the release binary, generates `AppIcon.icns`, packages and ad-hoc signs `SoraShot.app`, and creates `SoraShot.zip`.
