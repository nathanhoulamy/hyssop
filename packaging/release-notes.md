Hyssop is a keyboard-driven PDF reader for papers and textbooks, with real Vim motions. Move through the text by word, sentence and paragraph, and keep your highlights and notes in the PDF itself.

## New in 0.1.1

- **The cursor is easier to see.** It is now a solid block, and it lights up for a moment after a jump. Turn on Reduce Motion in macOS if you don't want the light.
- **More keys show the cursor**: `h`, `l`, `0` and `$`. On a page wider than the window, `h` and `l` still move the page sideways until there is a cursor.
- **Move between columns** (off by default): `l` at the end of a line goes to the next column, and `h` at the start goes back.
- **Highlight current line** (off by default): a band behind the line you are on.
- **Settings have three pages**: General, Reading and Appearance. The two new options, link style and page spacing are under Reading.
- **Fixed**: `$` followed by `j` could land before the end of the line, and `v` at the bottom of a page could start a selection outside the window.
- **For theme files**: the cursor is always solid, so an opacity for `cursor` has no effect any more.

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
