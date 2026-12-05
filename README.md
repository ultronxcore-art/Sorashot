# SoraShot

A lightweight, native macOS screenshot, annotation, OCR, and scrolling-capture menu bar app built with Swift 6, AppKit, ScreenCaptureKit, Vision, CoreImage, and Accelerate.

## Features

- **Area & Window Capture**: Fast capture overlay with pixel dimensions, a live magnifier, and a hex color picker (`C` to copy `#RRGGBB`).
- **Built-in Annotation Editor**: Rectangles, ellipses, arrows, freehand drawing, text, numbered step badges, mosaic/pixelate, blur, undo/redo, color presets, and stroke widths (`2px`, `4px`, `6px`).
- **OCR & Table Detection**: Extract plain text or structured tables (`Table Detected`) using Apple Vision, with one-click copy as Plain Text, Markdown Table, or TSV.
- **Long / Scrolling Screenshots**: Capture tall pages with manual scrolling or hands-free Auto Scroll, stitched automatically via Accelerate & CoreGraphics cross-correlation.
- **Always-on-Top Pin Window**: Float any capture or clipboard image above all Spaces with scroll-to-zoom (`20%–500%`), opacity control (`25%–100%`), OCR extraction, `⌘C` copy, `⌘S` save, and `⌘0` reset.
- **Export Formats**: Save as PNG, JPEG, TIFF, or PDF.
- **Customizable Shortcuts & Permissions**: Rebind global hotkeys and check Screen Recording / Accessibility permissions directly in Settings.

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
| Capture Area | `⌃⇧A` / `F1` |
| OCR Text / Table | `⌃⇧O` |
| Long Screenshot | `⌃⇧L` |
| Pin Clipboard Image | `⌃⇧P` |
| Copy Hex Color (in overlay) | `C` |

## Requirements

- macOS 14.0 or later
- Screen Recording permission (required for capture & OCR)
- Accessibility permission (optional, required for Auto Scroll in Long Screenshot)

## Installation

Download `SoraShot.zip` from the [Latest Release](https://github.com/ultronxcore-art/Sorashot/releases/latest), unzip it, and move `SoraShot.app` to `/Applications`.

## Building from Source

Requires Xcode / Swift 6 toolchain on macOS 14+:

```zsh
./build_app.sh
```

This builds the release binary, generates `AppIcon.icns`, packages and ad-hoc signs `SoraShot.app`, and creates `SoraShot.zip`.
