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
- **Page overview** (⌥⌘G): a grid of all pages; double-click a page to open it there
  - Select pages (⌘/⇧-click), then rotate, delete or drag them to a new place
  - **Insert** a blank page, or the pages of another PDF: all of them, or ranges typed as
    in a print dialog ("1–3, 7, 10-12"). From the Insert button (after the selection, or
    at the end), a page's context menu (before or after it), or by dropping PDF files
    between pages, which merges them into the document
  - **Copy and paste** pages between documents, and to and from Preview on the Mac
  - **New document** from the selected pages
  - Pages keep their annotations, and each change is one undo step
- **Fill in forms**: click a text field to type (Tab and ⇧Tab move between fields), tick
  checkboxes and radio buttons, pick from combo boxes and lists; each change is one undo step
- **Signatures**: draw one or type your name in a handwriting font, keep it, and place it with
  the Signature tool (click, or drag to size) or by clicking an empty signature field
- **Stamps**: the standard ones (Approved, Draft, Confidential…), your own text stamps
  (optionally with the date and time) and image stamps; resizing keeps their proportions
- Sidebar: thumbnails, outline, annotation list, search
- Standard PDF annotations, autosave, undo/redo, password-protected PDFs

Shortcuts: ⇧⌘A annotate mode, ⌃⌘1–9 tools, ⌘F search, ⌃⌘S sidebar, ⌥⌘I properties,
⌥⌘G page overview, ⌘+ / ⌘− / ⌘0 zoom.

## How it compares

NoteIt (the Apple app and the Windows and Linux app) next to other PDF annotators.
✅ yes · ◐ partly · — no. Other apps as of December 2026, free versions unless noted;
corrections are welcome.

| Feature                                   |        NoteIt         | Preview | Acrobat Reader | PDF Expert | Skim |     Okular     |      Xournal++      |
| ----------------------------------------- | :-------------------: | :-----: | :------------: | :--------: | :--: | :------------: | :-----------------: |
| Highlight, underline, strikethrough       |           ✅           |    ✅    |       ✅        |     ✅      |  ✅   |       ✅        |          ✅          |
| Squiggly underline                        | ◐ shows, can't create |    —    |       ✅        |     ✅      |  ✅   |       ✅        |          —          |
| Change a mark's text afterwards (handles) |           ✅           |    —    |       —        |     —      |  —   |       —        |          —          |
| Sticky notes                              |           ✅           |    ✅    |       ✅        |     ✅      |  ✅   |       ✅        |          —          |
| A note on any annotation                  |           ✅           |    —    |       ✅        |     ✅      |  ✅   |       ✅        |          —          |
| Freehand pen                              |           ✅           |    ✅    |       ✅        |     ✅      |  ✅   |       ✅        |          ✅          |
| Pressure-sensitive pen                    |           —           |    —    |       —        |     ✅      |  —   |       —        |          ✅          |
| Eraser for pen strokes                    |           —           |    —    |       —        |     ✅      |  —   |       —        |          ✅          |
| Smooth curves with editable points        |           ✅           |    —    |       —        |     —      |  —   |       —        |          —          |
| Rectangle                                 |           ✅           |    ✅    |       ✅        |     ✅      |  ✅   |       ✅        |          ✅          |
| Ellipse, straight line, arrow             |  ◐ no ellipse yet     |    ✅    |       ✅        |     ✅      |  ✅   |       ✅        |          ✅          |
| Dashed outlines, separate fill colour     |           ✅           |    —    |       ✅        |     ✅      |  —   |       —        |          —          |
| Text box                                  |           ✅           |    ✅    |       ✅        |     ✅      |  ✅   |       ✅        |          ✅          |
| Stamps and visible signatures             |           ✅           |    ✅    |       ✅        |     ✅      |  —   |       ✅        |          —          |
| Fill in forms                             |           ✅           |    ✅    |       ✅        |     ✅      |  —   |       ✅        |          —          |
| Annotation list in the sidebar            |           ✅           |    ✅    |       ✅        |     ✅      |  ✅   |       ✅        |          —          |
| Export annotations as text or Markdown    |           —           |    —    |      paid      |     ✅      |  ✅   |       —        |          —          |
| Print, with or without annotations        |           ✅           |    ✅    |       ✅        |     ✅      |  ✅   |       ✅        |          ✅          |
| Flattened copy (Save as PDF from Print)   |           ✅           |    ✅    |       ✅        |     ✅      |  ✅   |       ✅        |          ✅          |
| Replies, author, review status            |           —           |    —    |       ✅        |     ✅      |  —   |       ✅        |          —          |
| Rotate, delete and rearrange pages        |           ✅           |    ✅    |      paid      |     ✅      |  —   |       —        |          ✅          |
| Insert or merge pages                     |           ✅           |    ✅    |      paid      |     ✅      |  —   |       —        |          ✅          |
| Reloads when the file changes on disk     |           ✅           |    —    |       —        |     —      |  ✅   |       ✅        |          —          |
| Reopens a file where you left off         |           ✅           |    ✅    |       ✅        |     ✅      |  ✅   |       ✅        |          —          |
| macOS, iPadOS, Windows and Linux          |           ✅           |   Mac   |  Mac, Windows  | Mac, iPad  | Mac  | Linux, Windows | Mac, Windows, Linux |

## Build

Requires Xcode 16 or newer. Targets macOS 15+ and iOS 18+.

```bash
open apple/NoteIt.xcodeproj
```

Pick the *My Mac* or an iOS simulator destination and run. Source files live in
`apple/NoteIt/` as a synchronized folder: new files are picked up automatically.

To sign with your Apple developer team (needed for a device), copy
`apple/Config/Local.xcconfig.example` to `apple/Config/Local.xcconfig` and fill in your team ID.
Git ignores that file, so keep the team out of Xcode's Signing settings: a team picked
there is written into the project file.

## Layout

| Path | What |
|---|---|
| `apple/` | The macOS and iOS app (SwiftUI, PDFKit) |
| `apple/NoteIt/App/` | App entry point, menu commands |
| `apple/NoteIt/Document/` | `PDFFileDocument` — loading and saving |
| `apple/NoteIt/Editor/` | `EditorState` (tools, undo, search), annotation factory |
| `apple/NoteIt/Views/` | `AnnotatingPDFView` (mouse/touch input), sidebar, toolbar, inspector |
| `apple/NoteIt/Workspace/` | Home screen, tabs, recent files |
| `apple/NoteIt/Support/` | Cross-platform type aliases and helpers |
| `apple/Config/` | Info.plist, entitlements, signing settings |
| `desktop/` | The Windows and Linux app (Qt Quick, C++, MuPDF) — see its [README](desktop/README.md) |

## License

Note it is free software: you can redistribute it and/or modify it under the terms of the
[GNU General Public License](LICENSE) as published by the Free Software Foundation, either
version 3 of the License, or (at your option) any later version (`GPL-3.0-or-later`).

It is distributed in the hope that it will be useful, but WITHOUT ANY WARRANTY; without even
the implied warranty of MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE. See the
[LICENSE](LICENSE) for details.

Copyright © 2026 Ariel S. Boiardi

### Name and icon

The license covers the source code only. The names "Note it", "NoteIt" and 注 as the app's
name, and the app icon, are not licensed under the GPL. If you distribute a modified version,
give it a different name and icon so it is not mistaken for the official app.

## Contributing

Contributions are welcome. Please read [CONTRIBUTING.md](CONTRIBUTING.md) first: contributors
are asked to sign a Contributor License Agreement.
