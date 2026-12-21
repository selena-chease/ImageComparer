# Image Comparer for macOS

A lightweight, native SwiftUI + AppKit macOS app (`ImageCompare.app`) for quickly comparing original images against their upscaled `-X` and `-U` variants, inspecting fine details with synchronized zoom/pan, and curating folders with safe Trash & Undo support.

## Features

- **Automatic Variant Grouping (`-U > -X > Original`)**
  - Automatically scans a folder and groups files sharing the same base filename stem.
  - Recognizes trailing `-X` (Upscaled) and `-U` (Pro Upscaled) suffixes—for example, `photo.jpg`, `photo-X.jpg`, and `photo-U.jpg` are grouped under `photo`.
  - Automatically opens the highest-priority comparison pair by default (`-X` vs `-U` when all three exist, or lower vs higher priority when two exist), with quick variant-switcher pills in each pane header.
- **Two Comparison Modes**
  - **Side by Side**: Dual panes with variant badges, pixel dimensions, rounded aspect ratios, megapixels, file size, Reveal in Finder, and per-pane Trash actions.
  - **Split Curtain**: Overlaid A/B view with a draggable vertical divider for pixel-accurate inspection.
- **Synchronized Zoom & Pan**
  - Zoom up to 12× using trackpad pinch, `⌥`/`⌘` + scroll wheel, toolbar/menu shortcuts, or double-click (toggles 2.5× / Fit).
  - Pan smoothly with click-and-drag or two-finger scroll—zoom and pan stay locked across both panes.
- **Safe Curation, Type Renaming & Undo**
  - Rename a displayed image directly to **U** or **X** (`Change to U` / `Change to X`), or **Swap Types** (`⇧⌘T`) between the Left and Right variants safely on disk.
  - Move the left variant (`⌘1`), right variant (`⌘2`), both displayed variants (`⌘3`), or all non-preferred variants (`⌘K`) directly to the macOS Trash—never permanent deletion.
  - Instant **Undo (`⌘Z`)** restores trashed files and reverses type renames/swaps, with an optional **Confirm Trash** toolbar toggle.
- **Fast Workflow**
  - Filter by **Comparable** pairs or **All Images**, filter by **macOS Finder tag** (including **Untagged**), search by filename/subfolder, toggle **Include subfolders**, and sort by Name, Date Modified, File Size, Resolution, or Variant Count (ascending/descending).
  - Background decoding with EXIF orientation support, bounded image caching, and automatic preloading of adjacent groups.
  - Open folders via file picker, drag-and-drop (onto the window or app icon), or CLI path argument. Remembers your last opened folder.

## Supported Formats

`JPG` / `JPEG`, `PNG`, `WebP`, `HEIC` / `HEIF`, `TIFF` / `TIF`

## Requirements

- **macOS 14.0 (Sonoma)** or later
- **Xcode Command Line Tools** (`xcode-select --install`) to build from source — no third-party dependencies or Xcode project required.

## Building & Running

Build the standalone `ImageCompare.app` bundle:

```bash
chmod +x build.sh
./build.sh
```

`build.sh` compiles the Swift sources with `swiftc`, generates `AppIcon.icns` via `make_icon.swift`, bundles `Info.plist`, and ad-hoc signs `ImageCompare.app`.

Launch the app:

```bash
open ImageCompare.app
```

Or open a specific folder or image directly from the terminal:

```bash
open -a ./ImageCompare.app /path/to/images
# or
./ImageCompare.app/Contents/MacOS/ImageCompare /path/to/images
```

## Keyboard Shortcuts & Gestures

| Action | Shortcut / Gesture |
| --- | --- |
| Open Folder | `⌘O` |
| Reload Folder | `⌘R` |
| Previous / Next Group | `←` / `→` |
| Toggle Sidebar | `⌘B` |
| Toggle Side-by-Side / Split Curtain | `⌘\` |
| Swap Left & Right Panes | `⇧⌘S` |
| Zoom In / Out / Fit to Window | `⌘+` / `⌘-` / `⌘0` |
| Quick Zoom (2.5× / Fit) | Double-click canvas |
| Smooth Zoom | Pinch or `⌥` / `⌘` + Scroll |
| Pan (when zoomed) | Drag or two-finger scroll |
| Swap Left & Right Types | `⇧⌘T` |
| Move Left Variant to Trash | `⌘1` |
| Move Right Variant to Trash | `⌘2` |
| Move Both Variants to Trash | `⌘3` |
| Keep Preferred (U > X > Original) & Trash Others | `⌘K` |
| Undo (Trash / Rename / Swap) | `⌘Z` |

## Project Structure

```text
.
├── build.sh                     # Compiles sources, builds icon & ImageCompare.app
├── Info.plist                   # App metadata & supported document types
├── make_icon.swift              # Programmatic app icon generator
└── Sources/
    ├── ImageCompareApp.swift    # App entry point, CLI/open-file handling, menu commands
    ├── Models.swift             # Variant/group models, filename parser, folder scanner
    ├── AppState.swift           # ViewModel, async image decoding/preloading, Trash & Undo
    ├── CompareCanvas.swift      # Side-by-Side pane, Split Curtain view, zoom/pan gestures
    └── ContentView.swift        # Main window, sidebar, toolbar, bottom bar, keyboard monitor
```

## Support

If you find this app useful, you can support its development here:

☕ https://buymeacoffee.com/waikiki.com
