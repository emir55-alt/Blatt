<p align="center">
  <img src="bilder/banner.svg" width="100%" alt="Blatt. A grumpy zebra with a mane of dog-eared pages watches a text box being dragged wider until the word Blatt fits on one line. Drag a text box. It moves. That should not be news.">
</p>

<p align="center">
  <b>A native PDF app for macOS, for people who have to write on PDFs.</b><br>
  Fill in, sign, highlight, read code. Without fighting the text box.
</p>

<p align="center">
  <a href="https://github.com/emir55-alt/Blatt/releases/latest"><b>Download for macOS</b></a> ·
  <a href="#sound-familiar">Sound familiar?</a> ·
  <a href="#what-it-does">What it does</a> ·
  <a href="#keyboard">Keyboard</a> ·
  <a href="#build-it-yourself">Build it</a>
</p>

![A worksheet opens from the shelf, two formulas are typed and typeset, a text box is made narrower and dragged, then a sentence is highlighted](bilder/film.webp)

https://github.com/user-attachments/assets/7d929269-0a27-4327-a0ab-c377a625623a

I pulled a text box wider, and the PDF editor decided I wanted to type. So I wrote Blatt.

*Blatt* is German for sheet of paper, and for leaf. The zebra is neither. It was hired for its expression.

## Sound familiar?

| In the PDF editor you have | In Blatt |
|---|---|
| You drag a text box and end up typing in it. | Dragging only ever drags. You type after a double click, or in a box you just made. |
| The text wraps where it likes, or gets cut off. | Pull the side and the text flows again. The box grows with what you write. |
| Every new box is back to the default font. | Font, size and color carry over to the next one. |
| Answering a physics question means an equation editor. | Type `x^2`, `sqrt(2gh)` or `1/2`. It turns into math. |
| Once saved, your text is baked in. | Save, close, reopen: every box can still be edited. You bake it in when you hand it in. |
| Copied code arrives without its indentation. | Copied code keeps it. |
| The PDF was rebuilt, and you're back on page 1. | Blatt reloads it and stays where you were. |
| It crashed. | It reopens with your unsaved changes. |

## Install

1. Download `Blatt-0.5.1.zip` from the [latest release](https://github.com/emir55-alt/Blatt/releases/latest), unzip it and move **Blatt** to Applications.
2. Open it once. macOS will refuse, because the app is not notarized by Apple.
3. Go to **System Settings > Privacy & Security**, scroll down and click **Open Anyway**. You only do this once.

Needs macOS 26 on Apple Silicon. If you'd rather not trust a stranger's zip, [build it yourself](#build-it-yourself). The zebra wouldn't trust one either.

To make it your default, select a PDF in Finder, press ⌘I, choose Blatt under **Open with** and click **Change All**.

## What it does

### Writes on paper

Click an empty spot and type. Drag the box anywhere, onto the next page too. Pen, checkmarks and real form fields are there as well. Forms that are only printed work too, even scanned ones: click near a line, a cell or a checkbox, and your text sits on the line and your checkmark lands in the box. Sign on the trackpad with your finger or from a photo of your signature, and Blatt keeps it for next time.

| Type math like text | Forms and signatures |
|---|---|
| ![A worksheet with typed answers and typeset formulas](bilder/worksheet.png) | ![A filled-in form with a signature](bilder/form.png) |

⌘S writes into the same PDF and keeps your boxes editable. ⇧⌘E exports a flattened copy for whoever gets it.

### Reads like a book

The shelf keeps your last twelve files. Inside, the outline is on the left and the pages are a stack on the right. Hover over a link to see where it leads, follow it, and ⌘[ brings you back. There are tabs, two pages side by side, a split view, and night paper for the hours when the deadline is.

| The shelf | Night paper |
|---|---|
| ![The shelf with recent PDFs](bilder/shelf.png) | ![A page of code on night paper](bilder/night.png) |

### Marks and margin notes

Select text and press `1` to `4` for a color, `5` to underline, `6` to strike through, `N` for a note in the margin. They are ordinary PDF annotations, not a private format. All of them export as one Markdown page with quotes and page numbers. If you use [Heft](https://github.com/emir55-alt/Heft), they go straight into your notes.

![A book page with highlights in three colors, note markers at the page edge and all notes listed on the left](bilder/notes.png)

### Finds things

Search lists every match with its surroundings. Scanned pages work too: Blatt reads them with Apple's text recognition, on your Mac, so you can search, select and highlight a photo of paper.

| Search | A crooked scan, searchable |
|---|---|
| ![Search results with context](bilder/search.png) | ![A match highlighted in a tilted scan](bilder/scan.png) |

### And the rest

- **Pages**: drag to reorder, rotate, delete. Undo works.
- **Images**: opens PNG, JPG, HEIC, TIFF, GIF, WebP and BMP with the same tools. Save as a PDF or back into the image. The original goes to the Trash, not into the void.
- **Password-protected PDFs** open, umlauts in the password included.
- **Safe saving**: Blatt writes a copy, checks it, then swaps it in. If something changed the file meanwhile, it asks first.
- **No account, no cloud, no telemetry.** The app makes no network requests. Web links open in your browser.
- English and German, following your Mac.

## Keyboard

| Keys | What happens |
|---|---|
| ⌘E | Shelf |
| ⌘F, ⌘G | Search, next match |
| `1` `2` `3` `4` | Highlight the selection in yellow, green, pink, blue |
| `5` `6` `N` | Underline, strike through, note |
| `S` `H` `U` | Pen, checkmark, signature |
| ⌘[ ⌘] | Back and forward after following a link |
| ⇧⌘E | Export a flattened copy |

<details>
<summary>All the others</summary>

| Where | Keys |
|---|---|
| Files | ⌘O open, ⌘S save, ⇧⌘S save as, ⌘P print, ⌘W close, ⌘1 to ⌘8 switch tabs |
| Shelf | Arrow keys pick, Return or Space opens, Esc goes back to the page |
| Text boxes | ⌘B bold, ⌘I italic, ⌘U underline, arrow keys move by 1 pt, with ⇧ by 10 pt, ⌫ deletes, Esc lets go |
| Pages | ⌘L and ⌘R rotate |
| View | ⌘+ ⌘- zoom, ⌘0 actual size, ⌘9 fit width, ⇧⌘D night paper, ⌃⌘F full screen |

The pen is `S` for *Stift*, the checkmark `H` for *Häkchen*. The zebra speaks German.

</details>

## Good to know

- **It's version 0.5.1.** Keep a copy of anything you can't lose, as you would with any young editor.
- **Your text boxes are editable in Blatt only.** Other programs show them and can move them, but not change the text.
- **Protected PDFs** can only be saved as a copy, and they don't appear on the shelf.
- **Crash recovery** can miss the last second. It skips password-protected files, so their contents never land on disk unprotected.
- **Printed forms**: very narrow or very tall cells don't snap. Your text then stays where you clicked.
- Text recognition is set to German and English.
- Curly quotes in printed code are copied as curly quotes. Links into other files don't open.
- There is no light window, no redaction, and it's macOS only. The code comments are German.
- Printing on real paper and highlights in Acrobat have not been tested much. Tell me what you see.

Found a bug? [Open an issue](https://github.com/emir55-alt/Blatt/issues). A PDF that breaks it helps the most, as long as it's one you may share.

## Build it yourself

You need macOS 26 on Apple Silicon, the Command Line Tools with the macOS 26.5 SDK, and [Rust](https://rustup.rs). No Xcode. The first build compiles MuPDF and takes a few minutes.

```sh
git clone https://github.com/emir55-alt/Blatt.git
cd Blatt/app
zsh bauen.sh   # builds app/Blatt.app
open Blatt.app
```

`zsh bauen.sh installieren` also copies the app to `/Applications`.

<details>
<summary>Code layout and tests</summary>

- `app/quelle/`: the interface, SwiftUI and AppKit. PDFKit draws the pages.
- `app/kern/`: the Rust core `blatt-kern`. It writes PDFs with [MuPDF](https://mupdf.com) and builds the text index. One call per job, JSON in and out, described in [PROTOKOLL.md](app/PROTOKOLL.md) (German).
- `app/beispiel/`: the PDFs from the pictures above, with their Typst sources.
- `app/symbol/`: the zebra, drawn by a Python script.

The core has a test that needs no window: `python3 kern_test.py` (needs `pdftoppm` from Poppler). The others drive the real app through a test mode that keeps your own settings and shelf out of it. They need a second display, because the window never opens on your main one:

```sh
BLATT_APP=$PWD/Blatt.app python3 rauch.py $(mktemp -d)          # open, write, save, export
BLATT_APP=$PWD/Blatt.app python3 rettung_test.py $(mktemp -d)   # crash recovery
BLATT_APP=$PWD/Blatt.app python3 bild_test.py $(mktemp -d)      # images
BLATT_APP=$PWD/Blatt.app python3 sprache_test.py $(mktemp -d)   # English and German
BLATT_APP=$PWD/Blatt.app python3 einrast_test.py $(mktemp -d)   # snapping in printed forms
BLATT_APP=$PWD/Blatt.app python3 tempo_test.py some.pdf         # missed frames, any PDF with a few dozen pages
```

</details>

## License

[AGPL-3.0](LICENSE), because Blatt is built on MuPDF, which is too. The licences of all libraries ship inside the app. The interface is set in [Fira Sans](https://github.com/mozilla/Fira), under the SIL Open Font License.

Music in the video: ["Dance the Night Away"](https://freemusicarchive.org/music/beat-mekanik/single/dance-the-night-away) by Beat Mekanik, [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/), shortened.

Thanks to [Recto](https://github.com/by-sunny/recto), a friend's PDF reader, for good ideas about margin notes.
