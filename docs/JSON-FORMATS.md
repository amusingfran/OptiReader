# OptiReader: on-disk formats

All user data lives outside the PDF; OptiReader never writes next to, or into, the user's files.
Code references are to `Sources/ReaderKit`.

## Document ID

`DocumentID.hash(of:)` (`MarkStore.swift`) identifies a PDF by content, not path, so renaming or moving a file keeps its data.

SHA-256 over, in order: the file size as decimal ASCII text (e.g. `"1048576"`); the first 65 536 bytes; and, if the file is larger than 65 536 bytes, 65 536 bytes read from offset `max(65536, size - 65536)` (the last 64 KB, never overlapping the head). The ID is the first 16 bytes of the digest as 32 lowercase hex characters. It returns `nil` if the file cannot be read.
Two different files with the same size, head and tail share an ID (accepted trade-off).

## Per-document stores

Directory: `~/Library/Application Support/OptiReader/<store>/`, file `<documentID>.json`. Directories are created on first save; writes are atomic. Every mutation re-reads the file first, so two windows on the same PDF merge instead of overwriting.

### Coordinates

Everything geometric is in **PDF page space**, as PDFKit reports it: points (1/72 in), origin at the bottom-left, y growing upward, in the page's **unrotated** space (a `/Rotate` entry does not change these numbers). Values are absolute (a non-zero crop box origin is not subtracted). Page numbers inside the JSON are **0-based**, except in the `optireader://` link (see below).

### Marks: `marks/<id>.json` (`MarkStore`)

A JSON object: key = a single ASCII letter (`a-z`, `A-Z`; anything else is rejected on write), value = a `Location`.

| Key | Type | Meaning |
|---|---|---|
| `page` | integer | 0-based page index |
| `x`, `y` | number | point in page space where the mark was set (top-left of the visible area; `0` if unknown) |

```json
{
  "a" : { "page" : 11, "x" : 72, "y" : 640.5 },
  "B" : { "page" : 0, "x" : 0, "y" : 0 }
}
```
Written with sorted keys, pretty-printed.

### Annotations: `annotations/<id>.json` (`AnnotationStore`)

A JSON array of records, written sorted-keys and pretty-printed; dates are ISO 8601.

| Key | Type | Meaning |
|---|---|---|
| `id` | string (UUID) | record id; also stored as `userName` on the PDFKit annotation to recognise OptiReader's own |
| `kind` | string | `highlight`, `underline`, `strikeOut` or `note` |
| `page` | integer | 0-based page index |
| `boxes` | array of `{x, y, w, h}` | rectangles in page space (`x`,`y` = lower-left corner, `w`,`h` size, points); one per text line for markup, a single 20x20 box for a note |
| `color` | `{r, g, b, a}` | sRGB components 0...1; `a` is opacity |
| `text` | string | note text (empty for markup) |
| `created` | string | ISO 8601 date, e.g. `2026-11-15T10:30:00Z` |

```json
[
  {
    "boxes" : [ { "h" : 12, "w" : 180, "x" : 72, "y" : 600 } ],
    "color" : { "a" : 0.5, "b" : 0, "g" : 0.92, "r" : 1 },
    "created" : "2026-11-15T10:30:00Z",
    "id" : "0F8B8F4E-6C1B-4C58-9C0E-3C2A5E3B1A11",
    "kind" : "highlight",
    "page" : 3,
    "text" : ""
  }
]
```

### Notes: `notes/<id>.json` (`NotesStore`, `DocumentNotes`)

One object, sorted keys, pretty-printed. Every write re-reads the file first (two windows merge); an empty comment removes its key.

| Key | Type | Meaning |
|---|---|---|
| `version` | integer | `1` |
| `summary` | string | free Markdown note of the book. A line that is exactly `![pin](pin:<pin id>)` embeds that pin's crop in the app (the Markdown export turns it into a link) |
| `comments` | object `annotation id -> string` | Markdown comment under an annotation; keys are the `id` of `annotations/<id>.json` records |

```json
{"comments":{"0F8B8F4E-6C1B-4C58-9C0E-3C2A5E3B1A11":"Ver **Eq. 2.5**"},"summary":"Idea central\n\n![pin](pin:7E0B6C0A-1D5E-4E7C-8F40-2A8D2D6F5B10)","version":1}
```

### Pins: `pins/<id>.json` (`PinStore`, `Pin`)

`{"version":1,"pins":[…]}`; array order = panel order (changed by drag). Same re-read-before-write rule. Dates are ISO 8601. A missing `caption` means untitled.

| Key | Type | Meaning |
|---|---|---|
| `id` | string (UUID) | pin id |
| `page` | integer | 0-based page index |
| `rect` | `{x, y, w, h}` | region in page space (unrotated) |
| `caption` | string, optional | title, e.g. `Eq. (2.5)` |
| `created` | string | ISO 8601 date |

```json
{"pins":[{"caption":"Eq. (2.5)","created":"2026-11-20T10:30:00Z","id":"7E0B6C0A-1D5E-4E7C-8F40-2A8D2D6F5B10","page":27,"rect":{"h":90,"w":380,"x":100,"y":400}}],"version":1}
```

### Session: `session/<id>.json` (`SessionStore`, `SessionState`)

A single object (compact, key order unspecified), used to resume where reading stopped.

| Key | Type | Meaning |
|---|---|---|
| `page` | integer | 0-based page index |
| `x`, `y` | number | point in page space at the top-left of the view |
| `scale` | number, optional | zoom factor; absent (nil) means "fit width" |
| `autoCrop` | boolean | margin auto-crop on/off |
| `pageCount` | integer, optional | page count, for library progress (absent in old files) |
| `lastOpened` | number, optional | `Date` as seconds since 2001-01-01 (default `JSONEncoder`); absent in old files |

```json
{"page":7,"x":10,"y":20,"scale":1.5,"autoCrop":true,"pageCount":320,"lastOpened":780000000}
```

### Library recents: `library/recents.json` (`RecentsStore`)

In Application Support/OptiReader. Newest first, deduplicated by `documentID` (reopening moves the entry to the front and updates `path`), max 50, atomic writes.

```json
{"version":1,"items":[{"path":"/Users/a/Libro.pdf","documentID":"abc123","lastOpened":"2026-11-20T10:00:00Z"}]}
```

`lastOpened` is ISO 8601. A file that fails to decode is treated as empty.

### Library metadata cache: `~/Library/Caches/OptiReader/library/meta.json` (`MetadataCache`)

Disposable cache (safe to delete). Object `{"version":1,"entries":{<path>:{size,mtime,documentID?,title?,author?,pageCount?}}}`, `mtime` in seconds since 1970. An entry is valid only if `size` and `mtime` match the file. Bounded to 10 000 entries (oldest inserted dropped); insertion order is kept in `order`.

```json
{"version":1,"order":["/a.pdf"],"entries":{"/a.pdf":{"size":1024,"mtime":1700000000,"title":"A","pageCount":10}}}
```

## UserDefaults (app-wide)

Domain of the bundle `local.reader.app` (`~/Library/Preferences/local.reader.app.plist`).

| Key | Type | Owner | Meaning |
|---|---|---|---|
| `darkPages` | bool | `PagePreferences` | invert page colours (hue-preserving) |
| `sidebarMode` | string | `SidebarPreferences` | `thumbnails`, `outline` or `annotations`; absent = decide from whether the PDF has an outline |
| `tutorialShown` | bool | `FirstRunGate` (default key) | the tutorial has been opened once |
| `annotationSettings` | data (UTF-8 JSON) | `AnnotationSettingsStore` | see below |
| `libraryFolder` | string | `LibraryPreferences` | chosen library folder path; absent = none |
| `librarySource` | string | `LibraryPreferences` | `recents` (default) or `folder` |
| `libraryView` | string | `LibraryPreferences` | `grid` (default) or `list` |
| `librarySort` | string | `LibraryPreferences` | `recent` (default), `title`, `author`, `progress`, `added` |

`annotationSettings` holds an `AnnotationSettings` object:

| Key | Type | Meaning |
|---|---|---|
| `colors` | object `kind -> RGBA` | colour and opacity per tool; keys are the `kind` names above (required) |
| `recent` | array of `RGBA` | last used colours, newest first, max 8, same hue not repeated (optional) |
| `favorites` | array of `RGBA` | pinned colours, newest first, max 16, opacity always 1 (optional) |

```json
{"colors":{"highlight":{"r":1,"g":0.92,"b":0,"a":0.5},"underline":{"r":0.1,"g":0.45,"b":1,"a":1}},"recent":[],"favorites":[]}
```

## Deep link `optireader://` (`DeepLink`)

`optireader://open?path=<file path>&page=<n>&x=<x>&y=<y>` opens the PDF at an exact spot. The app registers the `reader` scheme; the Markdown export of annotations emits these links.

| Parameter | Type | Meaning |
|---|---|---|
| `path` | string, percent-encoded | absolute path of the PDF (required) |
| `page` | integer | **1-based** page number (the only 1-based number in the formats); default 1 |
| `x`, `y` | number | page-space point; `make` writes them truncated to integers (the export uses the top edge of the first box for `y`); default 0 |

`parse` requires scheme `reader` and a `path`; it does not check the host, ignores unknown parameters and clamps `page` to at least 1 (returned 0-based as a `Location`).

```
optireader://open?path=/Users/me/Papers/glauber1963.pdf&page=12&x=72&y=612
```

Optional `&split=1` (handled by the app, not by `DeepLink`): open the file in the other pane of the front window instead of a new window.

## Compatibility

Verified against the decoders (all use Swift's `Codable`):

- **Unknown keys are ignored** everywhere (synthesized decoders skip them), so files written by a newer version still load.
- **Missing keys do not default in general.** Synthesized decoding fails if a required key is absent. Only these are tolerant: `AnnotationSettings.recent` and `.favorites` (default empty; `colors` is required) and `SessionState.scale`, `.pageCount`, `.lastOpened` (optional).
- **A file that fails to decode is treated as empty, silently**: marks -> no marks, annotations -> empty list, session -> nothing to restore, annotation settings -> defaults. No version field exists. Because every write re-reads then rewrites the whole file, a mark or annotation added afterwards replaces the undecodable file, so a format change must stay backward compatible (add optional keys only).
- Missing colour for one tool in `AnnotationSettings.colors` falls back to that tool's default.
- A page index beyond the document's page count is not validated by the stores.

## OCR cache (`PageOCR`, optional, regenerable)

`~/Library/Caches/OptiReader/ocr/<documentID>/<page>.json` (page is **0-based**), written only when the user turns on "Reconocer texto en páginas escaneadas" and asks for that page. It is a cache: deleting it only costs a new recognition. Total cap 200 MB; when a write finds it over, the folders of the books modified longest ago are removed until ~150 MB (the open book last).

| Key | Type | Meaning |
|---|---|---|
| `version` | integer | `1`; other versions are ignored (re-recognised) |
| `page` | integer | 0-based page index |
| `lines` | array of `OCRLine` | reading order, top to bottom |

`OCRLine`: `text` (string), `x`, `y`, `w`, `h` (page space, unrotated, absolute, origin bottom-left, same convention as `Box`) and `confidence` (0…1, Vision). An OCR highlight is a normal `highlight` record whose `boxes` are the intersecting line rects and whose `text` holds the recognised quote (the Notes panel shows it).

```json
{"version":1,"page":99,"lines":[{"text":"The unitarity of the beam-splitter matrix","x":65,"y":591,"w":411,"h":14,"confidence":1}]}
```
