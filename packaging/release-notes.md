Hyssop is a keyboard-driven PDF reader for papers and textbooks, with real Vim motions. Move through the text by word, sentence and paragraph, and keep your highlights and notes in the PDF itself.

## New in 0.1.2

- **Your tabs come back.** When you start Hyssop, the tabs you had open are there again, in the same order and at the same pages, even after a crash. If you start it by opening a PDF, that PDF opens in front. To start with a new tab instead, turn off **Reopen tabs** in Settings.
- **PDFs reload when they change.** Rebuild a paper with LaTeX or Typst, and Hyssop shows the new version at the same place. If you have unsaved highlights or notes, it tells you instead of reloading. Type `:e!` to reload and discard them, or press `Shift-Cmd-s` to save a copy with them.
- **A new tab lists your recent PDFs**, the last one first. Type to filter them. `Tab` switches to all PDFs on your Mac, and back.
- **`gf` finds PDFs it used to miss.** Before, macOS could hide Documents, Downloads, Desktop and iCloud Drive from Hyssop without asking you. Now Hyssop explains why it needs these folders, and then macOS asks you about each one. You can say no, and Hyssop never asks for the whole disk.
- **Clear Menu** in **File > Open Recent** also clears the list in a new tab.
- **Recent PDFs are kept** even if **Resume where you left off** is turned off.
- **Fixed**: the cross that closes a tab was wider than it was high.

After this update, macOS may ask about the folders again, because Hyssop isn't signed with an Apple developer account.

Hyssop is a public beta. Keep a backup of PDFs that matter to you, and please [open an issue](https://github.com/nathanhoulamy/hyssop/issues) if something goes wrong.

## Install

You need a Mac with Apple silicon and macOS 15 or later. Download the `.dmg` below, open it, and drag Hyssop into Applications. Or use Homebrew:

    brew install --cask nathanhoulamy/tap/hyssop

To update with Homebrew, run `brew upgrade --cask hyssop`.

**First launch**: Hyssop isn't notarized by Apple, so macOS blocks it the first time. Close the warning, go to **System Settings > Privacy & Security**, and click **Open Anyway** next to Hyssop. The button is there for about an hour.

**Check the download** (optional): download the `.sha256` file too, then run this in the folder with both files. It should say `OK`. Homebrew does this for you.

    shasum -a 256 -c Hyssop-*.dmg.sha256

## Getting started

| Keys | |
|---|---|
| `Cmd-o` `gf` | open a file, or find any PDF on your Mac by typing part of its name |
| `j` `k` `Ctrl-d` `Ctrl-u` | scroll, scroll half a page |
| `w` `)` `}` | move the cursor by word, sentence or paragraph |
| `/` `n` | search as you type, next match |
| `v` `y` `s` `a` | select, copy, highlight, add a note |
| `gd` `Ctrl-o` | follow the reference under the cursor, go back |
| `:w` | save highlights and notes |
| `g?` | show all keys |

You can also use the mouse and the menus for most of this.

## Known limits

- You can open encrypted PDFs, with or without a password, but not save highlights or notes in them.
- Filling in forms, signing, editing text or pages, and searching scans without text are not supported.
- Hyssop has only been tested on macOS 27.3. It is built for macOS 15 and later, so please report how it runs on older versions.

See the [README](https://github.com/nathanhoulamy/hyssop#readme) for more, including how Hyssop compares in speed and size.
