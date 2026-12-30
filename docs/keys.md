# Keys

Press `g?` or `Cmd-/` to see all keys in the app, including your own. Type to find a key or an action. Press `Esc` or the same key again to close the list, or click outside it.

Most keys take a number in front: `5j` scrolls down five steps, and `3)` moves three sentences ahead.

The menus show the shortcut for each item too. Items you can't use right now are dimmed.

- [Moving](#moving)
- [Selecting and copying](#selecting-and-copying)
- [Highlights and notes](#highlights-and-notes)
- [References and jumps](#references-and-jumps)
- [Search](#search)
- [Lists](#lists)
- [Documents and tabs](#documents-and-tabs)
- [Saving and printing](#saving-and-printing)
- [Mouse and trackpad](#mouse-and-trackpad)
- [Slides for a talk](#slides-for-a-talk)
- [Your own keys](#your-own-keys)

## Moving

| Keys | |
|---|---|
| `j` `k`, Down, Up | scroll down or up |
| `Ctrl-d` `Ctrl-u` | half a page down or up |
| `Ctrl-f` `Ctrl-b`, Page Down, Page Up | a full window down or up, less two lines |
| `gg` `G` | first page, end of the document |
| `12G` `:12` | go to page 12 |
| `]]` `[[` | next or previous chapter |
| `w` `b` `e` | next word, previous word, end of the word |
| `)` `(` | next or previous sentence |
| `}` `{` | next or previous paragraph |
| `+` `-`, `Cmd-+` `Cmd--` | zoom in or out |
| `Ctrl-g` | show the page number |
| `F8` | switch between the original colors of the PDF and your theme |
| `go` | change the reading order, for the rare page whose text comes out scrambled |
| `Esc` | close a preview, end the selection, close a note, clear the search marks, or hide the cursor, in this order |

The cursor appears when you first move by word, sentence or paragraph, or press `h`, `l`, Left or Right. `0` and `$` also show it, at the start or end of the first line in view. Then `h` `j` `k` `l` and the arrow keys move it by letter and line, and `0` and `$` go to the start and end of the line. In papers with columns, `h` and `l` can also go from one column to the next: turn on [**Move between columns**](settings.md#settings) in Settings.

If the page is wider than the window, `h`, `l`, Left and Right move it sideways until there is a cursor. With a cursor, the page follows on its own.

After a jump, the cursor lights up for a moment so you can find it. Turn on Reduce Motion in macOS if you don't want that.

## Selecting and copying

| Keys | |
|---|---|
| `v` `V` `Ctrl-v` | select by letter, by line, or a block |
| `o` | go to the other end of the selection |
| `y` `Cmd-c` | copy the selection |
| `yw` `y2)` `y}` `yy` | copy the word, two sentences, up to the next paragraph, or the line |

`y` (copy) and `s` (highlight) work with any move and start at the cursor. If you don't see a cursor, press `w` first. You can also name a part of the text, as in `yis` or `vis`:

| After `y` or `s`, or in a selection | |
|---|---|
| `iw` `is` `ip` | the current word, sentence or paragraph |
| `i(` `i[` `i"` | what is inside the parentheses, brackets or quotes; `ib` and `i)` are the same as `i(` |
| `aw` `as` `ap` `a(` `a[` `a"` | the same, with the space next to it or the signs around it; only after `y` or `s` |

In a selection, repeat one to take more: `visis` selects two sentences.

Copied text has no line breaks inside a paragraph, and words split at the end of a line are joined. If you select lines or a block, the line breaks stay.

## Highlights and notes

| Keys | |
|---|---|
| `s` | highlight the selection in yellow |
| `2s` `3s` `4s` `5s` | highlight the selection in green, blue, purple or pink |
| `s)` `s}` `sis` `ss` | highlight up to the next sentence or paragraph, the current sentence, or the line |
| `a` | add a note next to the line, or highlight the selection and add a note to it |
| `c` `d` | edit or delete the highlight or note at the cursor |
| `]h` `[h` | next or previous highlight or note |
| `gh` | list all highlights and notes, also unsaved ones |
| `u` `Ctrl-r`, `Cmd-z` `Shift-Cmd-z` | undo or redo changes since the last save |

While you write a note, `Enter` or `Esc` keeps it, and `Shift-Enter` starts a new line. To read a note, move the cursor to it or click it.

## References and jumps

| Keys | |
|---|---|
| `f` | show letters on every link and reference in the window; type them to go there |
| `F` | the same, but show a preview |
| `gd` | go to the figure, equation, section, theorem or paper at the cursor, or to what the open preview shows |
| `K` | preview what is at the cursor |
| `Ctrl-o` `Ctrl-i` | go back or forward through your jumps |
| `''` | go back to where you were before the last jump |
| `ma` `'a` | set mark `a`, go to mark `a`; any letter works |

References work even if the PDF has no links. Web links open in your browser. Links to programs and other files are blocked.

## Search

| Keys | |
|---|---|
| `/` `?` | search forward or backward as you type |
| `n` `N` | next or previous match |
| `*` `#` | next or previous use of the word at the cursor |
| `Cmd-f` `Cmd-g` `Shift-Cmd-g` | the same as `/` `n` `N` |

The search bar shows the number of the match and how many there are. Search ignores case unless you type a capital letter. It finds phrases across line breaks and hyphens, and words with accents or ligatures.

## Lists

| Keys | |
|---|---|
| `gO` | table of contents, or the headings if the PDF has none |
| `gh` | highlights and notes |
| `gf` `:e` | PDFs on your Mac, the last used first; `Tab` for the recent ones |

Type a few letters to filter the list, as in fzf. Move with the arrow keys, `Ctrl-n` `Ctrl-p`, `Ctrl-j` `Ctrl-k` or the pointer. Press `Enter` or click to choose, or `Esc` to close the list and stay where you were.

**Open documents in** in Settings decides where a PDF opens. `Cmd-Enter` does the opposite: it uses the current tab if you chose a new one, and a new tab otherwise.

`gf` lists the PDFs that Spotlight knows. The first time, and again after an update, macOS asks if Hyssop may see Documents, Downloads, Desktop and iCloud Drive. PDFs in folders you don't allow are missing from the list. To change your answer, go to **System Settings > Privacy & Security > Files & Folders**. Hyssop never asks for the whole disk.

The list leaves out hidden folders, caches, the rest of `~/Library`, and files inside apps.

## Documents and tabs

| Keys | |
|---|---|
| `Cmd-o` | open files |
| `:e ~/paper.pdf` | open this file |
| `:tabe ~/paper.pdf` | open this file in a new tab |
| `Cmd-t` `:tabnew` | new tab |
| `gt` `gT`, `Ctrl-Tab` `Ctrl-Shift-Tab` | next or previous tab |
| `3gt`, `Cmd-1` to `Cmd-8` | go to a tab by its number; hold `Cmd` to see the numbers |
| `Cmd-9` | last tab |
| `Cmd-w` `:q` | close the tab; closing the last one closes the window |
| `Shift-Cmd-t` | reopen the tab you closed last, at the same page |
| `Cmd-q` `:qa` | quit |
| `:q!` `:qa!` | close the tab or quit without saving |
| `Cmd-,` | settings |
| `g?` `Cmd-/` `:help` `:keys` | show or hide all keys |

**Unsaved changes**: a dot on the tab marks them. When you close the tab or quit, Hyssop asks about each document. Press `Cmd-w` or `Cmd-q` again to save. To stop the question, change **Unsaved changes** in Settings.

**Quitting**: when you quit or close the window, your tabs come back the next time you start Hyssop. Tabs you close with `Cmd-w` or `:q` don't. To start with a new tab instead, turn off **Reopen tabs** in Settings.

**Tab bar**: it appears when you have two or more tabs. To put it at the bottom, left or right, use **Tab bar position** in Settings. If **Reduce motion** is on in macOS, tabs don't slide.

**Moving the window**: drag an empty part of the tab bar, or of the page at the top of the window.

**New tab**: it lists the PDFs you read in Hyssop, the last one first. Type to filter them, or press `Cmd-o` to open another file. `Tab` switches to all PDFs on your Mac, like `gf`, and back. What you typed stays.

**Updates**: **Hyssop > Check for Updates…** asks GitHub for the latest version. If there is a new one, **What’s New** shows what has changed, and **Install and Restart** installs it. The old version goes to the Trash. Hyssop asks about unsaved highlights and notes first, as when you quit, and comes back with the same tabs, even if **Reopen tabs** is off. If you cancel, nothing changes. Close other Hyssop windows before you update. Hyssop only installs versions signed by its developer and never checks on its own.

**File > Open Recent**: it lists the last ten documents you closed, if the files are still there. **Clear Menu** empties it, and the list in a new tab too. Documents still open where you left off.

**Passwords**: if a PDF needs one, Hyssop asks when you go to its tab. Press `Esc` to leave it locked, and `Enter` to be asked again. Hyssop forgets the password when you close the tab.

## Saving and printing

| Keys | |
|---|---|
| `:w` `Cmd-s` | save highlights and notes in the PDF |
| `:wq` | save and close the tab |
| `:w ~/copy.pdf` `Shift-Cmd-s` | save a copy with all highlights and notes, including unsaved ones |
| `:w! ~/copy.pdf` | the same, and replace the file if it exists |
| `:w!` | save in a signed PDF without being asked |
| `:e!` | reload the PDF and discard unsaved changes |
| `:print` `Cmd-p` | print, or save the pages as a PDF |

Hyssop only changes a PDF when you save it. It adds your highlights and notes at the end of a copy of the file, and then replaces the original with it. If something crashes, you have either the old file or the new one.

Saving a copy doesn't save the original. You stay in the original, and its changes stay unsaved.

**PDFs that change**: when another app changes an open PDF, as LaTeX does, Hyssop reloads it and you stay at the same place. If you have unsaved highlights or notes, Hyssop tells you instead and keeps the version you were reading. Type `:e!` to reload and discard your changes, or press `Shift-Cmd-s` to save a copy with them. On a network drive, and for PDFs over 50 MB on an external one, that copy is only possible before the file changes, so save often there.

**Signed PDFs**: if you save in a signed PDF, other apps will report that it was changed after signing. A certified PDF loses its certification. So Hyssop asks before the first save:

- **Save a Copy** puts your changes in a new file and leaves the original as it is.
- **Save Anyway** saves in the signed PDF. You aren't asked again while it's open.
- **Cancel** saves nothing. If you were closing the document, it stays open.

Hyssop doesn't ask if the PDF was already changed after its last signature.

**Encrypted and damaged PDFs**: you can't save highlights or notes in them, but you can save a copy of the file as it is.

**Printing**: pages print in their original colors, with all highlights and notes, as large as the paper allows. Wide pages are turned. You can choose the printer, pages, copies, paper size and two-sided printing, but there is no preview. **Save as PDF** saves the pages as they would print; to get the document itself, use `:w ~/copy.pdf`. Hyssop doesn't print PDFs that forbid it.

## Mouse and trackpad

| Mouse and trackpad | |
|---|---|
| drag | select; drag to the top or bottom of the window to scroll |
| double-click, triple-click | select a word or a paragraph |
| `Shift`-click | extend the selection to here |
| click | end the selection, show a note, or follow a link or reference |
| right-click | select a word, or choose a highlight |
| two fingers, or the wheel | scroll, also sideways when the page is wider than the window |
| pinch, or `Cmd` with the wheel | zoom at the pointer |
| click or drag a tab | show or move it |
| middle-click a tab, or click its cross | close it |
| click `+` next to the tabs | new tab |

When you select with the mouse, buttons appear to copy the text, highlight it in yellow or add a note. Click a highlight to change its color, edit its note or delete it. To finish writing a note, click outside it.

The keys work on a mouse selection too: `y`, `s`, `a`, or a move to extend it.

## Slides for a talk

Press `gp` or type `:present` to present: one whole page at a time, on black, in its original colors. For full screen, press `Ctrl-Cmd-F`. The pointer hides when you don't move it, and your Mac stays awake.

| While presenting | |
|---|---|
| `l` `j`, Right, Down, Space, Page Down, `Enter`, click, two fingers up or left | next slide; `3l` goes three ahead |
| `h` `k`, Left, Up, Page Up, Backspace, `Shift-Space`, two fingers down or right | previous slide |
| `gg` `G` `12G` `:12` | first slide, last slide, slide 12 |
| `.` | black screen; press it again, or go to any slide, to return |
| click a link | follow it |
| `Esc` `gp` `:present` | stop, and go on reading at this slide with your earlier zoom |

## Your own keys

Click **Edit…** next to **Keyboard shortcuts** in Settings, or create the file `~/.config/hyssop/keys` (`$XDG_CONFIG_HOME/hyssop/keys` if you use that variable). Write one shortcut per line, as in Vim:

    # Space and b turn pages, t is for the next match, and s does nothing
    map <Space> page-down
    map b page-up
    map t next-match
    unmap s

Changes apply when you save the file. In the [terminal](settings.md#the-command-line), `hyssop keys` lists the names of all actions, and `hyssop check` finds mistakes in the file.

To start from a list of all default keys, run this. It replaces the keys file you have:

    mkdir -p ~/.config/hyssop
    hyssop --print-keys > ~/.config/hyssop/keys

- **Special keys**: `<Esc>`, `<Tab>`, `<Space>`, `<Up>`, `<Down>`, `<Left>`, `<Right>`, `<PageUp>`, `<PageDown>`, `<F1>` to `<F12>`, and `<C-x>` for `Ctrl-x`. Write `<lt>` for the `<` key. `<C-i>` and `<Tab>` are the same key, as in a terminal.
- **Overlapping keys**: no shortcut can begin with another one. The new one replaces the old: after `map g undo`, `gg` and `go` are gone, and after `map sx undo`, `s` is gone. If two lines overlap, the later one wins.
- **`as` in a selection**: `yas` works, but in `vas` the `a` adds a note. For both to work, write `unmap a` and `map A add-note`.
- **Mistakes**: Hyssop skips a line it can't read, and shows which one and why. The file can be up to 32 KB.
- **Fixed keys**: you can't change shortcuts with `Cmd`, or the keys in lists, text fields and presentations.
- **Option key**: if you type brackets and braces with Option, as on an Italian keyboard, do the same here.
