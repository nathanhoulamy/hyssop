Hyssop is a keyboard-driven PDF reader for papers and textbooks, with real Vim motions. Move through the text by word, sentence and paragraph, and keep your highlights and notes in the PDF itself.

## New in 0.1.4

- **Pages look closer to the original.** Some text that was missing now shows up, and scans cut into strips have no lines between them. This comes from version 0.3.0 of the PDF engine, [sanguina](https://github.com/rafadc/sanguina).
- **No more empty notes in Preview.** Highlights without a note showed the icon of an empty one there. To remove it from highlights you've already saved, change their color and save again.
- **New tabs open without a flicker.** The panel with your recent PDFs was empty and too tall for a moment.

**To update**, choose **Hyssop > Check for Updates…**, or run `brew upgrade --cask hyssop`. 0.1.2 and older can't update themselves: download the `.dmg` below and drag Hyssop into Applications.

Hyssop is a public beta. Keep a backup of PDFs that matter to you, and please [open an issue](https://github.com/nathanhoulamy/hyssop/issues) if something goes wrong.

## Install

You need a Mac with Apple silicon and macOS 15 or later. Download the `.dmg` below, open it, and drag Hyssop into Applications. Or use Homebrew:

    brew install --cask nathanhoulamy/tap/hyssop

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
