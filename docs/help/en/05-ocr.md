# Scanned books (OCR)

Some PDFs are only pictures of pages: you cannot select, search or copy their text. {{app}} can recognize the text of those pages on demand, on your Mac, one page at a time. It is off by default and never scans a whole book in the background.

## Turn it on

Choose **View ▸ Recognize Text in Scanned Pages**. A check mark shows it is on. It only affects pages that have no text layer; normal pages are untouched.

## What you can do

- **Select and copy**: drag a rectangle over a scanned page. Right-click it for **Copy Text**, **Quote in Notes** or **Highlight**. A highlight keeps the recognized text in your notes.
- **Search**: with OCR on, a search also walks the scanned pages in the background. A small capsule at the bottom shows the progress ("Searching scanned pages · 12/448") and has a button to cancel. Results appear as the pages are recognized.
- **Reflowable text**: the reflowed view uses the recognized lines. Lines the recognizer is unsure about, such as equations, stay as image crops.
- **Notes panel**: annotations on scanned pages show the recognized text.

## What to expect

- The first recognition after installing or updating {{app}} takes about a minute while macOS prepares its text model. The capsule says "Preparing text recognition…". Cancelling does not lose the work: the page is finished and saved.
- After that, a page takes well under a second. Recognized pages are saved in the cache (`~/Library/Caches/OptiReader/ocr`, capped at 200 MB) and reused when you need them again. Older entries can be removed when the cache reaches its limit.
- Recognition runs in a separate helper process, which starts when needed and quits by itself after 30 seconds without work, so it does not use memory while you read.
- English and Spanish are recognized.
- Reference previews (equations, figures, citations) are not available on scanned books.
