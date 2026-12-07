# Test documents

Documents the Apple app's tests read (`apple/NoteItTests`), and for Export Annotations the
Windows and Linux app's too (`desktop/tests/tst_export.cpp`): both apps are checked
against the same files and the same expected Markdown. The tests made them, not taken
from anyone's files, and saved them as NoteIt saves (standard annotations; a Replace is a
StrikeOut linked to its Caret by /IRT), so any reader can open them: Preview, Acrobat,
`mutool show`, the Windows and Linux app.

| File                  | What's in it |
| --------------------- | ------------ |
| `export-marks.pdf`    | 2 Letter pages of five lines of 18 pt Helvetica. Each page has a Replace (“teh” → “the”), a Delete (“very very”), an Insert (“not” after “is”), a yellow highlight on “Pack my box” with the note “Check the quote”, and a sticky note in two lines. |
| `export-marks.md`     | What Export Annotations should write for `export-marks.pdf` as Markdown (title “Draft”). Written by hand, not made again. |
| `export-overflow.pdf` | One page of the same text with 30 sticky notes of long comments near the top: more than fit beside the page. |
| `export-rotated.pdf`  | Four 300 × 200 pages, each with a black square at 20…60, 20…60, turned 0°, 90°, 180° and 270°. |
| `readme-example.pdf`  | A short page of prose (“1 Introduction”) marked as an editor would: a deletion, two corrections, an insertion, a highlight with a question, a sticky note. Its proof is the picture in the main README. |
| `readme-example.md`   | What Export Annotations should write for `readme-example.pdf` as Markdown (title “Introduction”). Checked by hand. |

## Output

Every test run writes what it exported to `Output/` here (git ignores it), to open and
compare with the documents above (the desktop app's tests write theirs to
`desktop/tests/output/`, under the same names):

- `export-marks proof.pdf`, `export-overflow proof.pdf`, `export-rotated proof.pdf`: the
  proofs (each page beside a margin of notes);
- `export-marks.md`: the Markdown, to compare with `export-marks.md` here;
- `export-marks printed with notes in margin.pdf`: what the print panel's “Notes in margin”
  prints;
- `readme-example proof.pdf` and `readme-example.md`: the example in the main README.

## Making them again

```bash
cd apple
TEST_RUNNER_NOTEIT_MAKE_FIXTURES=1 xcodebuild test -project NoteIt.xcodeproj -scheme NoteIt \
    -destination 'platform=macOS' -only-testing:NoteItTests/AnnotationExportTests/testMakeFixtures
```

The main README's picture, `docs/export-proof.png`, is the README example's proof, drawn
by MuPDF from a test run's output (from the repository's top folder):

```bash
mutool draw -r 144 -o docs/export-proof.png "apple/TestData/Output/readme-example proof.pdf" 1
```
