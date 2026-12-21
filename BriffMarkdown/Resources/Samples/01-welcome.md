# Welcome to Briff Markdown

A calm place to read and write Markdown on your Mac. This Sample Vault is yours to explore — edits are saved automatically, so try switching to **Edit**, changing a sentence, and pressing the eye to see it rendered again.

> [!NOTE]
> The Sample Vault lives in your Application Support folder. Files you open from Finder are edited in place, and nothing is uploaded anywhere.

![An illustrated reading desk with a Markdown page, a notebook and a cup of coffee](assets/reading-desk.svg)

## One page, every format

Markdown should feel like writing — not like configuring a typesetting engine. The preview keeps your **emphasis**, *italics*, ~~strikethrough~~, `inline code` and [links](https://commonmark.org/help/) right where you expect them.

| What you write | How it appears | Best for |
| :--- | :--- | :--- |
| Tables | Clean, scrollable grids | Comparisons |
| Fenced code | Highlighted and copyable | Snippets |
| Math | Typeset with KaTeX | Formulas |
| Mermaid | Diagrams, drawn locally | Ideas in motion |

```swift
struct Note: Identifiable {
    let id = UUID()
    var title: String
    var body: String
}

let welcome = Note(title: "Welcome", body: "Read clearly. Shape freely.")
```

> [!TIP]
> Use the labeled **View** and **Edit** controls in the top bar to move between the rendered page and its Markdown source. The text stays in sync as you switch.

## Small conveniences

- [x] Open a single file for a quiet, focused read
- [x] Open a folder to browse its Markdown in the left-hand shelf
- [ ] Drag a file or folder onto the window
- [ ] Write your own notes in this vault

## A little formula

Inline math fits into a sentence: $e^{i\pi} + 1 = 0$. Display math gets room to breathe:

$$
\int_0^1 x^2\,dx = \frac{1}{3}
$$

The preview is rendered entirely on this Mac.[^stack]

```mermaid
flowchart LR
    A[Open a folder] --> B[Choose a thumbnail]
    B --> C[Read in Preview]
    C --> D[Refine in Edit]
    D --> C
```

[^stack]: No network connection is needed to render a document.
