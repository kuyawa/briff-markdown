# Briff Markdown

Briff Markdown is a simple macOS app for viewing and editing Markdown files.
Open a file for a focused read, or open a folder to browse and switch between
notes in a sidebar with thumbnail previews. Read the rendered page, switch to
Edit when you want to change the source, and let your changes save
automatically.

Requires macOS 14 or later.

## Download for macOS

Download the latest signed and notarized release from [GitHub Releases](https://github.com/kuyawa/briff-markdown/releases).
Unzip `Briff-Markdown-1.0.0.zip`, move **Briff Markdown.app** to Applications, and open it.
The app is signed with a Developer ID Application certificate and notarized by Apple.

## Screenshots

| Reading | Editing |
| :---: | :---: |
| ![Sample Vault in dark mode](Screenshots/05-sample-folder-dark.png) | ![The Markdown source editor](Screenshots/13-editor-dark.png) |

| Welcome | Light appearance |
| :---: | :---: |
| ![Briff Markdown welcome screen](Screenshots/02-welcome-light.png) | ![Sample Vault in light mode](Screenshots/06-sample-folder-light.png) |

## What it does

- **New, print and save** — create a new Markdown file with **New** (or `⌘N`),
  save edits with **Save** (`⌘S`), and print the rendered document with
  **Print** (or `⌘P`).
- **Open a file** — open `.md`, `.markdown`, `.mdown`, `.mkd`, `.mkdn`, `.mdwn`,
  `.mdtxt`, or `.txt` files with **Open File** (`⌘O`). New, Open, and Save sit
  together on the right of the top bar, just before View and Edit. A single
  file gets the whole window for a focused read.
- **Open a folder** — choose **Open Folder** (`⇧⌘O`) to browse the top-level
  `.md` files in a searchable sidebar with thumbnail previews. Subfolders are
  not scanned. Cards appear first; the selected file opens immediately and the
  other previews fill in asynchronously. Press the refresh button to pick up
  new files.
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
- **Pick up where you left off** — Briff Markdown remembers the last folder or
  single file you opened and restores it on the next launch.
- **Choose it as your default** — use **Briff Markdown → Set Briff Markdown as
  Default for Markdown Files** in the menu bar to make it the default app for
  Markdown files.
- **Handles the details** — headings, lists, task lists, tables, code blocks
  with copy buttons, quotes and callouts, footnotes, math, diagrams, and local
  images all come through in the rendered view.
- **Try it out** — choose **Explore Sample Vault** from the Open menu to browse
  a ready-made set of notes.

### Keyboard shortcuts

| Action | Shortcut |
| :--- | :--- |
| New file | `⌘N` |
| Open file | `⌘O` |
| Open folder | `⇧⌘O` |
| Close document | `⇧⌘W` |
| Save now | `⌘S` |
| Print | `⌘P` |
| View | `⌘1` |
| Edit | `⌘2` |
| Toggle file sidebar | `⌃⌘S` |
| Rescan folder | `⌘R` |
| Smaller / larger text | `⌘−` / `⌘+` |
| Default text size | `⌘0` |

## More screenshots

| Welcome in the dark appearance | Filtered thumbnail shelf |
| :---: | :---: |
| ![Welcome — dark](Screenshots/03-welcome-dark.png) | ![Search — light](Screenshots/07-search-light.png) |

| Math and a diagram in the rendered page | A syntax-coloured code sample |
| :---: | :---: |
| ![Math and diagrams](Screenshots/09-math-diagrams-dark.png) | ![Code — dark](Screenshots/10-code-samples-dark.png) |

| Larger reading text | The sidebar hidden, reading full width |
| :---: | :---: |
| ![Larger text — dark](Screenshots/11-larger-text-dark.png) | ![Sidebar hidden — dark](Screenshots/12-sidebar-hidden-dark.png) |

## Privacy

Briff Markdown does not collect any data. Your documents are read and saved
locally, and nothing is uploaded. There are no accounts, no sign-in, no
analytics, and no tracking. We don’t ask for personal information and we don’t
send your files anywhere.

If a document contains a web link or a remote image, opening that link or
loading that image may use your network connection. Your Markdown files
themselves always stay on your Mac.

## Setting Briff Markdown as the default app

To make Briff Markdown open Markdown files by default:

1. In the menu bar, choose **Briff Markdown → Set Briff Markdown as Default for
   Markdown Files**.
2. A confirmation appears. Choose **Set as Default** to continue, or **Cancel**
   to leave your settings unchanged.
3. If successful, Briff Markdown confirms that it is now the default app for
   `.md`, `.markdown`, `.mdown`, `.mkd`, `.mkdn`, `.mdwn`, and `.mdtxt` files.

Your current settings stay unchanged unless you confirm. To change the default
later, select a Markdown file in Finder and choose
**File → Get Info → Open With**.

## Running from source

Requires macOS 14 or later and Xcode.

Open `BriffMarkdown.xcodeproj`, choose the **BriffMarkdown** scheme, and press
Run. Or build a Release copy with:

```bash
./scripts/build-app.sh
```

The app icon and top-bar mark are generated from
[`Design/AppIconSource.jpg`](Design/AppIconSource.jpg) on Apple’s 824-on-1024
macOS icon grid:

```bash
swift scripts/make_icon.swift
```

## Signed and notarized release

The App Store package and the GitHub download are separate builds. To build and
notarize the GitHub distribution zip, install a Developer ID Application
certificate and an App Store Connect API key, then set these environment
variables for the key and run the script:

```bash
export NOTARYTOOL_KEY_PATH=/path/to/AuthKey_ABC123.p8
export NOTARYTOOL_KEY_ID=ABC123
export NOTARYTOOL_ISSUER_ID=00000000-0000-0000-0000-000000000000
./scripts/notarize-developer-id.sh
```

The script archives and exports with Developer ID signing and the hardened
runtime, submits a temporary zip to `notarytool`, staples the ticket to the app,
checks Gatekeeper acceptance, and writes `build/DeveloperID/Briff-Markdown-1.0.0.zip`.
It does not modify the App Store package or its archive.

## Apps for All

Check more business apps at [briff.net](https://briff.net) – tools and games at [kuyawa.net/apps](https://kuyawa.net/apps)  
Made with ♥️ by DeepSeek
