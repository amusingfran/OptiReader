# Notes, highlights and pins

## Annotate the page

1. Select text and choose **Annotate ▸ Highlight** (⇧⌘H), **Underline** (⇧⌘U) or **Strikethrough** (⇧⌘X). The annotation is made at once.
2. With no text selected, the same command arms the tool for the next selection (choose it again to disarm). **Annotate ▸ Annotation Palette…** (⇧⌘A, or the pencil in the toolbar) lets you pick Highlight, Underline, Strikethrough or Note; every text selection you make is then annotated automatically. **Read Only** stops it.
3. **Note** (⇧⌘N) arms the note tool: click where you want the sticky note and type in the popover.

The palette also sets the color, brightness and opacity of each tool, and keeps your favorite and recent colors (right-click a swatch to add or remove a favorite).

Right-click an annotation to edit its note, apply the current color and opacity, or delete it. Everything can be undone with ⌘Z. Annotations are kept in {{app}}'s own data folder, not inside your PDF, until you export.

## The right panel

**View ▸ Right Panel** (⌥⌘0, last button in the toolbar) opens two tabs.

- **Notes**: a Markdown **Summary** for the book (use **Edit** and **Done**), followed by one entry per annotation in page order, with its quote, color and an optional comment. Filter by color chip or with the search field.
- **Pins**: small crops of the page you want to keep at hand. Drag to reorder, double-click a title to rename it, and right-click for **Insert into Notes**, **Rename** and **Delete**. Inserted pins appear inside the summary.

Select text and choose **Quote in Notes** from the context menu to add it, with a link back to the page, to the summary.

## Pins and floating snapshots

- **View ▸ Floating Snapshot** (⇧⌘K) lets you drag a rectangle on the page. It becomes a small floating window that stays on top, sharp at any size. Its **Pin** button saves it to the Pins tab.
- The pin button in a [reference preview](03-references.md) does the same.

## Export

There is no fixed export folder: each time, {{app}} asks for the name and the place to save the file. macOS usually suggests the last folder you used, so check it before you click **Save**.

- **Annotate ▸ Export Summary as Markdown…** and **Export .md…** in the Notes tab write a Markdown file with your summary, annotations grouped by color or in page order, pins and links of the form `optireader://open?path=…&page=…`. Opening such a link brings {{app}} to the exact spot.
- **Annotate ▸ Export with Annotations…** (⇧⌘E) saves a copy of the PDF with the annotations inside ("name (annotated).pdf"). The original is never touched.
