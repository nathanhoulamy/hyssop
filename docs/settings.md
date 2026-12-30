# Settings, themes and the command line

- [Settings](#settings)
- [Custom themes](#custom-themes)
- [The command line](#the-command-line)
- [Opening PDFs](#opening-pdfs)

## Settings

Press `Cmd-,` to open Settings. Changes apply right away to all open documents.

General:

- **Unsaved changes**: when you close a document with unsaved highlights or notes, Hyssop asks whether to save them (the default), saves them or discards them. Before the first save into a signed PDF it always asks, and if saving fails, the document stays open
- **Open documents in**: a new tab (the default), the current tab or a new window, which has a process of its own. A document that is already open is shown, and an empty tab is always used first
- **Resume where you left off**: documents reopen at the last page you read. On by default. Hyssop remembers the last 1000 documents. If you turn this off, they open at the first page, but still appear in a new tab and in **File > Open Recent**
- **Reopen tabs**: when you start Hyssop, your open tabs come back in the same order. On by default. Tabs you closed stay closed. If you had several windows, the tabs of the one you closed last come back. If you start Hyssop by opening a PDF, it opens in front, next to your tabs. With **Open documents in** set to a new window, only that PDF opens, and it replaces the tabs from last time
- **Keyboard shortcuts**: `Edit…` opens the file with your own keys, see [keys.md](keys.md#your-own-keys)
- **Default PDF reader**: opens all PDFs in Hyssop
- **Command-line tool**: installs the [`hyssop` command](#the-command-line)

Reading:

- **Highlight current line**: shows a band behind the line of text at the cursor. Off by default
- **Move between columns**: at the end of a line, `l` goes to the line beside it in the next column, and at the start of a line, `h` goes back. While you select text, they stay in their line. Off by default
- **Link style**: for links with a box around them in the PDF, as LaTeX makes them: the original box (the default), a thin underline, or hidden. The pointer still becomes a hand over a link, and without the box the link under the pointer is tinted
- **Page spacing**: 0 to 100 points, 12 by default. The space above the first page does not change

Appearance:

- **Appearance**: light, dark, or the same as the system
- **Light theme** and **Dark theme**: Ayu, Catppuccin, Dracula, Everforest, Flexoki, GitHub, Gruvbox, Kanagawa, Monokai, Night Owl, Nord, One, Rosé Pine, Sepia, Solarized, Tokyo Night, or a [custom theme](#custom-themes)
- **Custom themes**: `Open Folder` shows the folder with your theme files
- **Show title bar**: a title bar with the close, minimize and zoom buttons, off by default. With the tab bar at the top, the buttons are in the tab bar
- **Tab bar position**: top (the default), bottom, left or right. The tab bar is shown when two or more tabs are open
- **Seamless background**: matches the background to the page color of the theme, or to white without one, so that the pages have no visible edges. Off by default. Scans and pages with their own background color keep a visible edge
- **App icon**: the icon in Finder and the Dock. It stays when you update Hyssop

By default, PDFs keep their original colors. If you choose a theme, it colors the pages and the window, but photographs stay as they are. Press `F8` to switch between the original colors and your theme.

## Custom themes

Click **Open Folder** next to **Custom themes** in Settings. This opens `~/.config/hyssop/themes` (`$XDG_CONFIG_HOME/hyssop/themes` if you use that variable). The first time, Hyssop creates the folder with a sample theme in it.

Each file is a theme, and the file name is its name. A theme has a light part, a dark part, or both, and each part needs three colors:

    [light]
    paper = #faf4ed
    text = #575279
    accent = #286983

    [dark]
    paper = #191724
    text = #e0def4
    accent = #c4a7e7

`accent` is the color of the selection and the cursor. Choose your theme under **Light theme** or **Dark theme** in Settings; a theme with both parts is in both lists. Changes apply when you save the file.

Hyssop mixes the other colors from these three. You can also set them yourself:

| Color | |
|---|---|
| `surround` | behind the tabs, and behind the pages unless **Seamless background** is on |
| `bar` `bar-text` `bar-dim` | the bar for commands, searches and messages, its text, and its less important text |
| `raised` | lists, notes and buttons |
| `chosen` `chosen-text` | the selected row of a list, and its text |
| `hint` `hint-text` | the letters that `f` shows on links: background and text |
| `cursor` | the cursor, which is always solid: an opacity is accepted, but has no effect |
| `selection` `found` `found-here` | the selection, search matches and the current match; these take an opacity, as in `selection = #c4a7e7 30%` |

- Colors above the first heading apply to both parts, unless a part sets its own.
- A file without headings is a light or a dark theme, depending on its paper.
- Text needs a contrast of at least 4.5 to the paper. Other text that would be hard to read is made a little stronger.
- If a file has a mistake, Hyssop shows where it is and uses the default colors.
- A theme with the name of a built-in one replaces it.

## The command line

Homebrew installs the `hyssop` command with the app. Otherwise, click **Install** next to **Command-line tool** in Settings. This puts a link in `/usr/local/bin`, or in `~/.local/bin` if the first needs a password. If your shell doesn't look there, Hyssop tells you which line to add. You can also run `/Applications/Hyssop.app/Contents/MacOS/hyssop install-cli`.

You can use it to change settings, open PDFs, and check your themes and [keys](keys.md#your-own-keys). Open windows follow within a second:

    hyssop settings                          # all settings and their values
    hyssop settings set dark-theme Nord
    hyssop settings set closing save
    hyssop settings set links underline
    hyssop open book.pdf --page 212
    hyssop keys ctrl-d                       # what a key does; without a key, list all
    hyssop check                             # find mistakes in themes, keys and settings

Add `--help` to any command to see what it does.

**AI agents** can set up Hyssop for you if they can use a terminal. Try: "Set up the Iceberg theme for me in Hyssop. Begin with `hyssop guide`." The guide explains the files, the settings and common tasks for the version you have. `hyssop guide --skill` prints a `SKILL.md` for agents that use skills.

## Opening PDFs

Open PDFs with `Cmd-o`, with **Open With** in Finder, or by dropping them on the Hyssop icon or window. To open all PDFs in Hyssop, use **Default PDF reader** in Settings.

Each PDF is read in its own process, so a damaged file can only affect its own tab.
