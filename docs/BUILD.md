# Building OptiReader

## What you need

- macOS 26 or later on Apple silicon.
- The Command Line Tools (`xcode-select --install`). The full Xcode is not needed.
- `python3`, which comes with the Command Line Tools.

## Build and install

```bash
git clone https://github.com/amusingfran/OptiReader.git && cd OptiReader && ./scripts/install.sh
```

That builds the app, puts it in `/Applications` and registers it with macOS. If OptiReader is running, it is closed first. An app you build yourself opens without the security warning.

| Script | What it does |
| --- | --- |
| `scripts/bundle.sh` | Builds `build/OptiReader.app` |
| `scripts/install.sh` | The same, then installs it in `/Applications` |
| `scripts/make-dmg.sh` | Builds the app and packages `build/OptiReader-<version>.dmg` with its checksum |
| `scripts/test.sh` | Runs the tests |
| `scripts/compile_strings.py` | Turns `Localizable.xcstrings` into the `.strings` files that SwiftPM bundles |

If the project folder is in iCloud Drive, put the build folder somewhere else with `SCRATCH=/tmp/optireader ./scripts/test.sh` (it also works with `bundle.sh`). Otherwise iCloud tries to sync it and the build becomes very slow.

## Where things are

| Folder | Contents |
| --- | --- |
| `Sources/ReaderKit` | Logic without UI: reference parsing, equation index, jump history, marks, storage, strings |
| `Sources/ReaderPDF` | The layer over PDFKit: hover detection, previews, crops, reflow |
| `Sources/ReaderApp` | The app: windows, tabs, panels, Library, menus |
| `Sources/readerocr` | Separate helper process for text recognition |
| `Sources/helpgen`, `Sources/HelpGenKit` | Builds the Help Book from `docs/help` |
| `Sources/tutorialgen` | Builds the PDF tutorials (English and Spanish) from `Sources/ReaderKit/TutorialContent*.swift` |
| `Sources/refprobe` | Command-line tool that measures how many references resolve in a PDF |
| `Tests` | Unit tests |

The modules keep the project's first name, *Reader*. Code comments are mostly in Spanish.

## Texts and translations

Edit `Sources/ReaderKit/Resources/Localizable.xcstrings` and run `python3 scripts/compile_strings.py`. `bundle.sh` also does it for you. The help pages are Markdown files in `docs/help/en` and `docs/help/es`.

## Icon

`Resources/AppIcon.icon` is the Icon Composer source. `Resources/Assets.car` and `Resources/AppIcon.icns` are its compiled versions, kept in the repository because compiling them needs the full Xcode.

## Signing

`bundle.sh` signs ad hoc, which is enough to run the app on your own Mac. To distribute it without the security warning, sign it with a Developer ID certificate and notarize the DMG with `xcrun notarytool`.
