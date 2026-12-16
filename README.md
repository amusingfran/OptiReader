<p align="center"><img src="docs/icon.png" width="128" alt="OptiReader icon"></p>

<h1 align="center">OptiReader</h1>

<p align="center"><b><i>Fiat lux: let no equation remain in the dark.</i></b></p>

<p align="center">A light, native PDF reader for macOS, built for people who read papers and textbooks.<br>A gift to the scientific community: free, open source, no account, nothing leaves your Mac.</p>

<p align="center">
<a href="https://github.com/amusingfran/OptiReader/releases/latest"><b>⬇ Download for Mac</b></a> ·
<a href="docs/presentation/OptiReader-presentation-en.pdf">Presentation (PDF)</a> ·
<a href="https://github.com/sponsors/amusingfran">♥ Donate</a> ·
<a href="README.es.md">Español</a>
</p>

![Pointing at "Eq. (1.3)" shows that equation in a floating preview](docs/screenshots/xray.png)

You are on page 400. The text says *"substituting Eq. (3.14) into (7.2)…"*. In most readers you scroll back 250 pages, look, and then try to find where you were. In OptiReader you rest the pointer on **Eq. (3.14)** and the equation comes to you.

## X-ray: see what a reference points to

Rest the pointer on an equation, figure, section or citation. OptiReader shows a sharp, vector crop of it without leaving the page. **It also works when the PDF has no links**, because OptiReader reads the text and finds the destination itself.

| Figures | Citations |
| --- | --- |
| ![Preview of a figure](docs/screenshots/xray-figure.png) | ![Preview of a bibliography entry](docs/screenshots/xray-citation.png) |

- If an equation number appears in several places, step through the candidates with **‹ ›**.
- **Go to That Page** jumps there, and Backspace brings you back.
- **Show in Other Pane** opens it next to what you are reading.
- The pin button keeps it at hand for later.

On the author's main test book, a quantum optics textbook, 832 of its 840 equation references resolve to a destination.

## Read two things at once

![A paper and a book side by side](docs/screenshots/split.png)

Split the window with two places in one book, or two different PDFs. Each pane has its own position, zoom, history and marks. There are tabs, separate windows and a full jump history too.

## Pages that adapt to you

| One column at a time, sepia | Reflowable text, equations kept sharp |
| --- | --- |
| ![Reader mode](docs/screenshots/reader-mode.png) | ![Reflowed text](docs/screenshots/reflow.png) |

**Reader Mode** crops the margins, zooms to one column and switches to sepia in one step. **Reflowable text** rewraps the page to the window and keeps equations and figures as vector crops. There are dark pages, a reading guide and margin cropping.

![Dark mode with a split view and a preview](docs/screenshots/dark.png)

## Notes that stay yours

![Highlights and the Notes panel](docs/screenshots/notes.png)

- Highlight, underline, strike through and add notes. Your PDF is never modified: annotations live in OptiReader's own folder until you export.
- Each book has a Markdown summary, with your highlights, comments and pins below it.
- Export to **Markdown**, with links that reopen the exact spot, or to a **copy of the PDF** with the annotations inside. You choose the folder each time you export.

| Pins | Floating snapshot | Annotation palette |
| --- | --- | --- |
| ![Pins panel](docs/screenshots/pins.png) | ![A figure floating over the page](docs/screenshots/snapshot.png) | ![Color palette](docs/screenshots/palette.png) |

## Your library, and your scanned books

| Library | Text recognition in scanned pages |
| --- | --- |
| ![Library](docs/screenshots/library.png) | ![Search in a scanned document](docs/screenshots/ocr.png) |

The **Library** shows your recent books or a whole folder, with your progress. It uses Calibre covers and metadata when they are there. **Text recognition** is optional, runs on your Mac and works one page at a time, so you can search, copy and highlight old scans.

## Install

You need **macOS 26 or later** on a Mac with **Apple silicon** (M1 or newer).

1. Download `OptiReader-1.0.2.dmg` from the [latest release](https://github.com/amusingfran/OptiReader/releases/latest) and open it.
2. Drag **OptiReader** onto the **Applications** folder.
3. Open it. macOS will say it cannot verify the app. Click **Done**.
4. Go to **System Settings ▸ Privacy & Security**, scroll down and click **Open Anyway**. You only do this once.

Steps 3 and 4 are there because the app is not notarized by Apple, which needs a paid developer account. If you prefer not to trust a download, [build it yourself](docs/BUILD.md): it takes one command and no Xcode.

To check your download, compare the result with the `.sha256` file in the release:

```bash
shasum -a 256 ~/Downloads/OptiReader-1.0.2.dmg
```

To make it your default reader, select a PDF in the Finder, press ⌘I, choose OptiReader under **Open with** and click **Change All…**.

**To uninstall**, drag the app to the Trash. Your notes are in `~/Library/Application Support/OptiReader` and the cache is in `~/Library/Caches/OptiReader`; delete those folders too if you want nothing left.

## First five minutes

1. Press **⌘O** and open a paper, or drag it onto the window. You can practise with the [sample documents](docs/samples).
2. Rest the pointer on something like "Eq. (2)" or "[4]".
3. Click it to jump there. Press **Backspace** to return.
4. Press **C** to fit one column, and again for the next one.
5. Select a sentence and press **⇧⌘H** to highlight it. Press **⌥⌘0** to see your notes.

| Key | Action | Key | Action |
| --- | --- | --- | --- |
| Backspace / ⇧Backspace | Back / forward in jump history | ⌥⌘D | Split view |
| **m** + letter | Mark this position | ⇧⌘O | Open a PDF in the other pane |
| **'** + letter | Go to that mark | ⌥⌘R | Reader Mode |
| **C** | Fit to column | ⇧⌘M | Crop margins |
| **R** | Reflowable text | ⇧⌘K | Floating snapshot |
| **G** | Reading guide | ⇧⌘H | Highlight |
| ⌘F | Search | ⇧⌘E | Export with annotations |

The first time you open the app, it shows a 21-page tutorial; it stays in **Help ▸ OptiReader Tutorial**. The full guide is in **Help ▸ OptiReader Help** and in [docs/help/en](docs/help/en/index.md). The interface follows your Mac's language, in English or Spanish.

## Light by design

Swift, AppKit and PDFKit, with no third-party libraries. Measured by the author on one Mac during development:

| | |
| --- | --- |
| Download | 3.6 MB |
| Memory with a 1,363-page textbook open | 117–147 MB |
| Memory with two PDFs in a split view | 212 MB |
| CPU while you read without touching anything | 0 % |

## Privacy

OptiReader has no network code: no account, no analytics, no update checks. Text recognition uses the one built into macOS, on your Mac. Your notes are plain JSON and Markdown files in [a documented format](docs/JSON-FORMATS.md).

## Known limits

- No reference previews on scanned books, not even after recognizing their text.
- A reference can have more than one plausible destination. That is why the preview offers candidates, and it can be wrong.
- The first text recognition takes about a minute while macOS prepares its model. The boxes around results in scanned pages are approximate.
- There are no automatic updates. Watch this repository to hear about new versions.

## Contribute

Bug reports are welcome in [Issues](https://github.com/amusingfran/OptiReader/issues). The most useful ones name a PDF that anyone can download and the reference that failed. To work on the code, start with [docs/BUILD.md](docs/BUILD.md).

## Support OptiReader

OptiReader is free, with every feature included, and it will work the same whether you donate or not. If it saves you time and you want to help it grow, you can donate through [GitHub Sponsors](https://github.com/sponsors/amusingfran). Thank you!

Sharing it with a colleague or reporting a bug helps too.

## License

[MIT](LICENSE) © 2026 amusingfran. Use it, change it, share it, teach with it.

The documents in the screenshots were written for this project. They are in [docs/samples](docs/samples), under the same license.
