# Note it (注)

An open-source PDF reader and annotator for macOS, iPadOS and iOS — no subscription, no cloud, your documents never leave your device.

Built with SwiftUI and Apple's PDFKit. Annotations are saved as standard PDF annotations, so they show up in Preview, Acrobat and other readers.

## Features (v0.2)

- **View / Annotate modes**, opaque chrome floating on the canvas as rounded islands; pages fade and blur softly under the toolbar
- **Annotate strip**: highlight, underline, strikethrough, pen, note, area (drag a box around a figure or equation) — each tool remembers its colour
- **Floating markup bar** when you select text: highlight colours, underline, strike, copy
- **Properties panel**: colour, pen thickness and comment of the selected annotation, or of the active tool
- **Hand + text tool**: over text the pointer selects; anywhere else (margins, images) drag to move the page
- Click to select an annotation, drag notes and drawings to move them, Delete to remove, Esc to deselect
- **Page overview**: grid of all pages; select (⌘/⇧-click), rotate, delete; double-click to open
- Sidebar: thumbnails, outline, annotation list, search
- Standard PDF annotations, autosave, undo/redo, password-protected PDFs

Shortcuts: ⇧⌘A annotate mode, ⌃⌘1–6 tools, ⌘F search, ⌃⌘S sidebar, ⌥⌘I properties,
⌥⌘G page overview, ⌘+ / ⌘− / ⌘0 zoom.

## Build

Requires Xcode 16 or newer. Targets macOS 15+ and iOS 18+.

```bash
open NoteIt.xcodeproj
```

Pick the *My Mac* or an iOS simulator destination and run. Source files live in
`NoteIt/` as a synchronized folder: new files are picked up automatically.

## Layout

| Path | What |
|---|---|
| `App/` | App entry point, menu commands |
| `Document/` | `PDFFileDocument` — loading and saving |
| `Editor/` | `EditorState` (tools, undo, search), annotation factory |
| `Views/` | `AnnotatingPDFView` (mouse/touch input), sidebar, toolbar, inspector |
| `Support/` | Cross-platform type aliases and helpers |
