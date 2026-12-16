# Equations, figures and citations

Rest the pointer on a reference in the text and {{app}} shows what it points to, without leaving the page.

## What it recognizes

- **Equations**: "Eq. (3.14)", "Equation 3.14", or just "(3.14)".
- **Figures, sections and chapters**: "Fig. 2", "Figure 2.1", "Section 4.2", "Chapter 3".
- **Citations**: numeric ones such as [12], [3–5] and [3, 7], and author–year ones such as (Smith 2019) or Smith et al. (2019). {{app}} finds the entry in the book's References or Bibliography.
- **Links inside the PDF**: the destination the author set, which is more reliable than searching the text.

## The preview

- The preview is a sharp, vector crop of the destination, as big as the page is zoomed (at least 1.25x). It follows the page tone.
- An equation can have several candidates. Use the **‹ ›** buttons, or the ← and → keys, to step through them. The caption shows the reference, the position ("2/5") and the page. A caption that ends in "mention" means the match is a mention in the prose, not the equation itself.
- **Go to That Page** jumps there (Back returns). **Show in Other Pane** opens the destination in the other half of a split view.
- The pin button saves the crop as a pin (see [Notes, highlights and pins](04-notes.md)).
- Click the reference itself to jump straight to the destination.

## Good to know

- It works from the book's text layer. On a scanned book there is nothing to read until the pages are recognized, and even then reference previews are not available (see [Scanned books](05-ocr.md)).
- The first lookup in a very large book can take a few seconds; later ones are instant. The equation index is stored in the cache and rebuilt automatically when needed.
- If the destination cannot be found, a short message at the bottom says so.
