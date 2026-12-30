Hyssop is a keyboard-driven PDF reader for papers and textbooks, with real Vim motions. Move through the text by word, sentence and paragraph, and keep your highlights and notes in the PDF itself.

## New in 0.1.3

- **Hyssop can update itself.** Choose **Hyssop > Check for Updates…**, then **Install and Restart**. Hyssop downloads the new version, checks that it was signed by the same developer, and opens again with your tabs. The old version goes to the Trash. Hyssop goes online only when you choose this, and never checks on its own.
- **macOS remembers the folders you allowed.** Until now it could ask about them again after every update.

**Install this version by hand.** 0.1.2 and older can't update themselves, so download the `.dmg` below and drag Hyssop into Applications, or run `brew upgrade --cask hyssop`. macOS may block Hyssop once more (see **First launch**) and ask about your folders once more. Later versions come with **Check for Updates…**.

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
