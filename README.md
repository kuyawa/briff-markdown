# Briff Markdown

Briff Markdown is a simple macOS app for viewing and editing Markdown files.
Open a file for a focused read, or open a folder to browse and switch between
notes in a sidebar with thumbnail previews. Read the rendered page, switch to
Edit when you want to change the source, and let your changes save
automatically.

Requires macOS 14 or later.

## Screenshots

| Reading | Editing |
| :---: | :---: |
| ![Sample Vault in dark mode](Screenshots/05-sample-folder-dark.png) | ![The Markdown source editor](Screenshots/13-editor-dark.png) |
| The left-hand thumbnail shelf and rendered page in dark mode. | The source editor. |

| Welcome | Light appearance |
| :---: | :---: |
| ![Briff Markdown welcome screen](Screenshots/02-welcome-light.png) | ![Sample Vault in light mode](Screenshots/06-sample-folder-light.png) |
| A quiet start with Open File, Open Folder, or the Sample Vault. | A folder library in the light appearance. |

## What it does

- **Open a file** — open `.md`, `.markdown`, `.mdown`, `.mkd`, `.mkdn`, `.mdwn`,
  `.mdtxt`, or `.txt` files with **Open File** (`⌘O`). A single file gets the
  whole window for a focused read.
- **Open a folder** — choose **Open Folder** (`⇧⌘O`) to browse every note in a
  searchable sidebar with thumbnail previews. Click a card to view that file;
  press the refresh button to pick up new files.
- **Read or edit** — use **View** and **Edit** in the top bar (or `⌘1` and
  `⌘2`) to switch between the rendered page and the Markdown source. Both stay
  in sync.
- **Make it comfortable** — change the text size from 12 to 24 px, and choose
  System, Light, or Dark appearance from the top bar or the View menu.
- **Stay in flow** — edits save automatically, you can drop a file or folder
  onto the window, and the sidebar can be hidden from **View → Toggle File
  Sidebar** (`⌃⌘S`).
- **Everything stays on your Mac** — files are opened and saved where they
  live. No account is needed and nothing is uploaded.
- **Handles the details** — headings, lists, task lists, tables, code blocks
  with copy buttons, quotes and callouts, footnotes, math, diagrams, and local
  images all come through in the rendered view.
- **Try it out** — choose **Explore Sample Vault** from the Open menu to browse
  a ready-made set of notes.

### Keyboard shortcuts

| Action | Shortcut |
| :--- | :--- |
| Open file | `⌘O` |
| Open folder | `⇧⌘O` |
| Close document | `⇧⌘W` |
| Save now | `⌘S` |
| View | `⌘1` |
| Edit | `⌘2` |
| Toggle file sidebar | `⌃⌘S` |
| Rescan folder | `⌘R` |
| Smaller / larger text | `⌘−` / `⌘+` |
| Default text size | `⌘0` |

## More screenshots

| | |
| :--- | :--- |
| ![Welcome — dark](Screenshots/03-welcome-dark.png) | ![Search — light](Screenshots/07-search-light.png) |
| Welcome in the dark appearance | Filtered thumbnail shelf |
| ![Math and diagrams](Screenshots/09-math-diagrams-dark.png) | ![Code — dark](Screenshots/10-code-samples-dark.png) |
| Math and a diagram in the rendered page | A syntax-coloured code sample |
| ![Larger text — dark](Screenshots/11-larger-text-dark.png) | ![Sidebar hidden — dark](Screenshots/12-sidebar-hidden-dark.png) |
| Larger reading text | The sidebar hidden, reading full width |
| ![Single file — light](Screenshots/20-single-file-light.png) | ![Source editor — light](Screenshots/21-editor-light.png) |
| A single file with no folder sidebar | The source editor in the light appearance |

## Running from source

Requires macOS 14 or later and Xcode.

Open `BriffMarkdown.xcodeproj`, choose the **BriffMarkdown** scheme, and press
Run. Or build a Release copy with:

```bash
./scripts/build-app.sh
```
