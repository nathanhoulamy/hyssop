# How the code is organised

Two processes run from one binary, and a third while something is printed. The **window** draws, takes keys and owns the files. The **engine** (`--engine FILE`) parses the PDF, which is untrusted, inside a sandbox that cannot write files, start programs or use the network. The third (`--on-paper`) is in the same sandbox: it reads the PDF with PDFKit and writes the pages that are printed.

| Module | Does | May know about |
|---|---|---|
| `text` | reading order, motions, selections of one page | nothing else |
| `fold` | the plain form of letters, in which things are looked for, and the way back | `text` |
| `search` | finding a phrase while the text of the document arrives | `text`, `fold` |
| `fuzzy` | choosing among many lines by a few letters | `fold`, the package `fuzzy` |
| `mention` | what the text refers to: figures, equations, sections, theorems, papers | `text` |
| `target` | what a page has that can be referred to, and the box that shows it | `text`, `mention` |
| `reference` | which target a mention means, page by page, and a table of contents made of headings | `text`, `mention`, `target` |
| `viewport` | position, zoom, movements that take time, the soft ends, and one page fitted into the window for a talk | nothing else |
| `glide` | a value on its way to where it belongs: how long that takes, and how fast it is | nothing else |
| `wheel` | what two fingers on a trackpad and the wheel of a mouse mean: where a gesture belongs, its direction, when it ends | nothing else |
| `keymap` | from keys to commands: counts, sequences, operators, and the name of each action | `text` |
| `keyfile` | the reader's own file of keys: where it is, what its lines say, making the first one, and whether it is another one now | `keymap` |
| `help` | everything there is to do, in words and in groups, with the keys of now: every action, the commands of `:`, the keys with Cmd, the mouse | `keymap`, `keyfile` |
| `places` | marks and the list of jumps | nothing else |
| `prompt` | the history of `:` and what a line means | nothing else |
| `annotation` | highlights, notes, and the log of changes that are not saved yet | nothing else |
| `finder` | searching inside a session: where it begins, where it goes, what comes back | `session`, `search` |
| `notebook` | highlights and notes inside a session: adding, changing, undoing, going from one to the next | `session`, `annotation` |
| `guide` | following references inside a session: hints, going there, what a preview shows | `session`, `reference` |
| `objects` | text objects inside a session: words, sentences, paragraphs, and what is in parentheses or quotes | `session`, `text` |
| `chooser` | the lists to choose from (contents, highlights and notes, documents): their rows, which are shown, where a choice leads | `session`, `notebook`, `fuzzy` |
| `session` | cursor and selection, and what each command does | all above but `prompt` |
| `preferences` | the table of all settings, what is chosen for all documents, and the store that it is in | nothing else |
| `bookmark` | where the reader stopped in each document, for the last thousand, and which were open last | `viewport`, `preferences` |
| `theme` | every colour by what it is for, how the others are mixed of three, and the look a page is drawn in | `annotation` |
| `themes` | the themes to choose from: those that come with the application, and the reader's own files | `theme`, `keyfile` for lines that are wrong and for the folder |
| `recolour` | the colours of a drawn page turned into those of a theme, as ink over clear paper | nothing else |
| `annotation_reader` | the annotations of a page, in points of the page as displayed; runs in the engine | the vendored engine, `annotation` |
| `annotation_writer` | from changes to the bytes that are added to the file; runs in the engine | `annotation_reader` |
| `signature` | whether a document is signed or certified, with nothing added since; runs in the engine | the vendored engine, `annotation` |
| `engine` | answers requests about one document | `theme`, `recolour`, `annotation`, the three above, the vendored engine |
| `pipe` | carries requests and checks every answer | `engine`, `packed`, `text`, `reference`, `theme`, `annotation` |
| `save` | adds an update to the file, which is whole at any moment, or puts the document with it into another file; sets the version aside that a tab has opened; never looks into the bytes | `pipe`, `annotation` |
| `documents` | which PDFs this Mac has, by way of Spotlight, those that come from the Finder, the file picker and the pointer, and opening one in a window of its own | `chooser` |
| `printing` | where a copy waits to be printed, the panel, and the process that puts the pages on paper | nothing else |
| `errands` | threads beside the window: questions to the engines, one for each tab, which it keeps going, saves and copies, the version of its file that a tab reads and whether there is a newer one, and the search for documents | `pipe`, `save`, `documents`, `fuzzy` |
| `packed` | the pixels of a drawn page in fewer bytes: the engine packs them, and what the window shows is unpacked and checked | none |
| `sheets` | the drawn pages, packed, and what the graphics card has of them: the strips that are seen or near | `packed`, `viewport`, `theme` |
| `figure` | the picture in a preview, cut out of a drawn page | `sheets`, `guide` |
| `tab` | one open document: its session, its drawn pages and its talk with its engine | `session`, `sheets`, `figure`, `Block` in `cursor`, `mouse`, `errands`, `printing`, `bookmark`, `wheel` |
| `mouse` | selecting with the mouse, what a click means, and the pinch | `session`, `Tab` in `tab` |
| `surface` | what everything over the pages and the start page is made of: the material, the text field, and the distances and radii that they share | `theme`, `chooser` for cutting a text, `Msg` in `view` |
| `view` | the pages with all that is marked on them, the line for commands, searches and messages, and the panels beside a place | everything above, `linkmark`, `cursor`, `Tool` in `popup`, `App` in `window` |
| `cursor` | the part of `view` that draws the cursor: the solid block with its letter in another colour, cut out of the drawn page, the band behind its line, and the glow after a jump, whose numbers are all there | `view`, and everything above |
| `popup` | the part of `view` that draws the tools beside a selection or a highlight, and the card of a note; what the tools do | `view`, and everything above |
| `linkmark` | the part of `view` that marks the links whose box in the file is left out: the line under the words, and the tint of the one under the pointer | `view`, and everything above |
| `editor` | writing in the card, with a text view of the system (`editor.m`) | `popup`, `App` in `window` |
| `password` | the question for the password of a document: when a tab asks, how that looks, and the way of the answer to its engine | `surface`, `editor` for the field, `errands`, `App` in `window` |
| `panel` | the list to choose from, over the pages and in the start page: the field, the rows and which part of them is seen | `surface`, `view`, and everything above |
| `keysheet` | the sheet with all the keys over the pages: what is looked for in it, its columns, opening and closing, and telling of it once | `help`, `fuzzy`, `view`, `App` in `window` |
| `tabs` | the row of tabs: which is seen, where a document opens, closing with the question to save, opening again, and coming back with the next start | `tab`, `documents`, `App` in `window` |
| `strip` | the strip that shows them at any side of the window, said once along the strip and across it, the title bar that one at the top takes the place of, how it follows them when they change, what the mouse does on it, and the keys that it shows with Cmd | `glide`, `tabs`, `view` |
| `start` | the start page of an empty tab around that list, and how many rows it has, there and elsewhere | `panel`, `tabs`, `strip` |
| `present` | giving a talk: when it begins and ends, its own keys, clicks and gestures, and drawing one slide on black | `tabs`, `strip`, `view`, `viewport` |
| `menus` | the menus: their items, the command and the key of each, and when it is grey or has a check mark | `help`, `tabs`, `popup`, `present` |
| `updates` | how an update goes together with the tabs: asking for one, closing the window for it, and what the next window tells | `tabs`, `usage`, `preferences` |
| `window` | what the tabs share (`App`), what lies over what, keys and events, and the loop that keeps it all going | everything above |
| `usage` | the table of all commands of the command line, what a line means, and the help made of it | `preferences`, `themes` |
| `commands` | doing what a line asks for, and the answer in words and in JSON; files of the reader's are only read | `usage`, `help`, `themes`, `bookmark` |
| `manual` | the guide to the files, the settings and the usual tasks, for people and AI agents | `usage`, `preferences`, `themes`, `keyfile` |
| `flicker` | the part of `bench` that zooms, jumps and goes to other tabs quickly and counts the frames without all of a page | `sheets`, `App` in `window` |
| `swipes` | the part of `bench` that scrolls as trackpads and mice do, and writes down where the page is in every frame | `App` in `window` |
| `pace` | the part of `bench` that says what a picture costs while a key is held, and what the program costs while nothing happens | `Probe` in `bench` |
| `bench` | measures and checks the real window from the inside | everything above |

Dependencies go downwards in this table only. Logic that can be computed from values lives in a module without windows, files or processes, so that it can be tested without them.

Beside these are seven files in Objective-C, each called through an `extern service`:

- `shell.m` has the little that the toolkit cannot do on macOS, and what the hidden runs below need.
- `documents.m` is how documents reach the application: from the Finder, the file picker and the pointer. It also opens one in a window of its own, and asks Spotlight for them.
- `menus.m` puts the items of `menus` into the menus of the toolkit, and queues what is chosen. It knows only the last state of each item that the loop handed over, since the loop stands still while a menu is open.
- `printing.m` shows the panel for printing, starts the process that makes the pages, and hands what comes out to the printing system. That process is in there too, and only it loads PDFKit.
- `editor.m` is the text view in which notes are written, and the field for the password of a document.
- `settings.m` is the window of the settings, in AppKit, and the store. It decides nothing: what a value means is in `preferences`, which reads them all in every turn of the loop, as that takes 2 µs, and so sees within a moment what was chosen in the process of another window.
- `updates.m` asks GitHub for the latest release, fetches it, proves that it is ours, and puts it into the place of the application. Nothing else uses the network. Where it asks is in `updates_from.h`.

`AGENTS.md` says how a key and a page go through these parts, and where to add an action, a setting, a theme or a command.

## Looking at the window without showing it

These use the real window with real events, never show it, and leave a picture of it at the end:

- `--keys FILES PICTURE KEYS` types into it, and says what each key did. A key from U+E201 to U+E2FF only waits, for as many tenths of a second, and tells of it, so that a script can change a file meanwhile.
- `--mouse FILES PICTURE KEYS GESTURES` uses the mouse before that, as in `'d 200 300, m 420 300, u 420 300'`, where `k 118 0` presses the key with that code.
- `--scroll FILES PICTURE GESTURES` uses the trackpad and the wheel, and prints where the page is in every frame.
- `--flicker FILES PICTURE SCRIPT` changes what is seen as fast as a person can, and counts the frames without all of a page.
- `--pace FILES PICTURE KEYS [MB]` holds `j` down, types the keys, and lets nothing happen for four seconds. It says what the pictures cost, how often the loop turned meanwhile, and the memory at rest. While that is more than so many MB it waits for the graphics driver, which gives its own back late when other programs draw, for half a minute at most.

`FILES` is `a.pdf:b.pdf`, or empty for the start page. How keys and gestures are written is said at `shell_press` and `shell_point` in `shell.m`, and in `swipes` and `flicker`. With two tabs or more, each line ends with their row. A window of its own is only told of. The environment gives such a run what belongs to it:

- `HYSSOP_DEFAULTS`: a domain for its settings. A run without `FILES` then begins with the tabs that the one before ended with, unless `reopensTabs` is 0 in there
- `XDG_CONFIG_HOME`: a folder for its keys and themes
- `HYSSOP_CHECK_SIZE='{1000,800}'`: the size of the window, which is otherwise that of the screen
- `HYSSOP_CHECK_FILES`: what the file picker chooses and what `f` drops, and the first of them is where a copy is saved
- `HYSSOP_CHECK_PRINT`: what is chosen in the panel for printing, which is always Save as PDF, such as `2-3:/a/b.pdf`. Without it the panel is cancelled
- `HYSSOP_CHECK_LIST`: the documents of this Mac
- `HYSSOP_CHECK_ACCESS=SECONDS`: `gf` first says that macOS will ask for folders, as in the application. macOS is not asked, but with `HYSSOP_CHECK_LIST` the search takes so long after Continue
- `HYSSOP_CHECK_FILM`: a file for each frame that is drawn, one after the other: the seconds as a double, width and height as `u32`, and the pixels as BGRA. They take much room, so the window is best small

`--bench FILE PICTURE` measures scrolling, and is the only one that shows the window.

These print and open no window: `--annotations FILE PAGE` the highlights and notes of a page (the first is 0) as JSON, `--references FILE` what every page refers to and where that is. `--annotate FILE < CHANGES.json` saves changes to annotations, or with `--annotate FILE COPY` into a copy. `--on-paper FILE FIRST LAST WIDTH HEIGHT` gives these pages as a PDF for paper of this size, in points. A password that FILE needs comes in the standard input.

## Rules

- One function does one thing at one level of detail. When a function needs comments to separate its steps, the steps become functions.
- Names say what a thing is, in plain English and in full: `select_block`, not `inside`. Short names only for the usual ones in a few lines (`i`, `t`, `x`).
- Constants have names, units and a reason. Comments say why, never what.
- A choice among cases is an `enum`, not a number. Numbers appear only where they cross the pipe.
- No abstraction before its second use. No dead code, no options nobody asked for.
- What comes from a PDF or from the engine is checked where it enters: sizes, counts, offsets, finite numbers.
- The password of a document is in the field, on the thread of its tab and in its engine, for a print also with the panel and its process, and nowhere else. It is overwritten when it is wrong and when the tab closes, and never gets into arguments, files, settings or messages. What AppKit copies of it for its field we cannot reach: that stays in the memory of the window until the program ends.
- Every module with logic has tests that fail when the logic breaks. Speed is claimed only with a measurement.
- A shortcut with a known limit gets a `ponytail:` comment that names the limit and the way out.
- Changes in `vendor/` stay minimal and are listed in `vendor/sanguina/README.md`.

## Release

`version` in `package.blood` is raised and `packaging/release-notes.md` says what is new. Then, on a clean `main` that is pushed:

    JUDGES=PYTHON tools/check.sh --all
    export SIGN_AS='Hyssop Release'
    tools/package.sh && tools/disk_image.sh
    gh release create v0.1.2 build/Hyssop-0.1.2.dmg build/Hyssop-0.1.2.dmg.sha256 --draft --target main --title "Hyssop 0.1.2, public beta" --notes-file packaging/release-notes.md

`codesign` uses the private key for the application and for the image, and macOS may ask whether it can: Allow, each time. With Always Allow, whatever runs on this Mac could sign a release without anybody knowing. The link **What’s New** in Hyssop opens the page of the release.

The image is downloaded from the draft with a browser and started once, as a stranger would. If all is well, it goes out, and the cask that belongs to this image into `Casks` of [homebrew-tap](https://github.com/nathanhoulamy/homebrew-tap), which is beside this folder:

    gh release edit v0.1.2 --draft=false
    cp build/hyssop.rb ../homebrew-tap/Casks/hyssop.rb
    git -C ../homebrew-tap add Casks && git -C ../homebrew-tap commit -m "hyssop 0.1.2" && git -C ../homebrew-tap push
    brew tap nathanhoulamy/tap && brew update && brew trust --cask nathanhoulamy/tap/hyssop && brew audit --cask --online nathanhoulamy/tap/hyssop

For the maintainer, who has the private folder of the website beside this one: `git fetch --tags && python3 ../hyssop-site/tools/check_facts.py` then says whether the website still has the right keys, themes and brew commands.

`disk_image.sh` makes another image each time, with another checksum, so the image, its `.sha256` and the cask are always of the same run. The template of the cask is `packaging/hyssop.rb`.

### The certificate

`Hyssop Release` is a certificate that signs itself. The application only takes an update that is signed with the same one as itself, so GitHub, or somebody who gets into the account there, cannot make one. The public part is `packaging/certificate.pem`. The private key is in the login keychain of the maintainer, and in a backup:

1. In Keychain Access, choose **login** and **My Certificates**, select **Hyssop Release** with its key, and choose **File > Export Items…** in the format `.p12`. It asks for a new password for the file, and then for that of the Mac.
2. The file and its password go into the password manager.
3. These two print the same if the backup has the right key. Then the file is deleted from the disk.

       openssl pkcs12 -in FILE.p12 -nodes | openssl pkey -pubout
       openssl x509 -in packaging/certificate.pem -noout -pubkey

On another Mac, the file is opened with Keychain Access and put into **login**. No trust has to be given to it.

If the key is lost, **Certificate Assistant** in Keychain Access makes another certificate for code signing, and everybody has to install the next version by hand once. If it is stolen, the same, and the page of the releases says so. A thief would still need the account at GitHub to offer an update, as Hyssop asks nobody else.

A build without `SIGN_AS` is for the Mac that it was made on, and cannot update itself. `tools/trial.py` makes two trial applications to try an update out as a reader does, beside the one that is installed.

### Without an identity of Apple

macOS does not know our certificate, so it stops the first start of a downloaded copy until it is allowed in the settings. With an account at Apple this goes away: `SIGN_AS='Developer ID Application: ...' tools/package.sh`, and before `disk_image.sh`:

    ditto -c -k --keepParent build/Hyssop.app build/Hyssop.zip
    xcrun notarytool submit build/Hyssop.zip --keychain-profile PROFILE --wait
    xcrun stapler staple build/Hyssop.app

## Checks

    blood check && blood lint app
    blood test app

`tools/check.sh` runs these and the hidden checks below, one after the other, with documents that it makes: that is what has to be right before a merge. After a small change, `tools/check.sh NAME` runs these and one of the others, such as `tools/check.sh menus`. The tests of `vendor/` and two of the programs only run when something that they are about is not as in `main`, and with `--all`, which is for a release. `JUDGES` is the Python for `check_annotations.py`, one that has pymupdf, pypdfium2, pikepdf and numpy. What tests of several modules share is in `app/samples.blood`.

The programs in `tools/` can also be run alone, each with its use on top. None of them shows a window. If `check_flicker.sh` finds a page that is missing, it may be a Mac that was busy or a real fault that shows once in many runs: it is run again and looked into, and never passed over.

| Program | Checks | When |
|---|---|---|
| `check_cli.py` | every command and every example of the help, in an application of its own: answers, exit statuses, JSON, files | in `check.sh` |
| `check_settings.sh` | the controls of the settings, and draws them | in `check.sh` |
| `check_flicker.sh` | that no page is missing or partly there in any frame, while zooming, jumping, changing tabs, colours and width as fast as a person can | in `check.sh` |
| `check_scrolling.py` | where the page, or a list, is in every frame, against the events sent of a trackpad and of wheels, also with the tabs at the left of the window, and what the mouse selects beside them | in `check.sh` |
| `check_copies.py` | saving copies, the question before a save into a signed document, the one for a password, and printing in the window, with "Save as PDF" as the printer, and that the engine and the process that prints are in their sandbox | in `check.sh` |
| `check_reload.py` | what an open document shows after its file was changed, slowly, by another file, by garbage, all the time, or while there is something to save, that an engine that dies is started again, and that every frame shows the old version or the new one | in `check.sh` |
| `check_menus.py` | what the menus have, show and allow in four situations, choosing from them, their keys with Cmd, and Open Recent. And which tabs come back after closing, quitting and a crash, also with two windows. `--list` prints all menus | in `check.sh` |
| `check_updates.py` | updating a real application from a server on this Mac: what the reader sees and can do meanwhile, that the tabs come back, and that an answer, an image or an application that is not right is refused. It takes some minutes | in `check.sh`, if anything about updates is not as in `main`, and before a release |
| `check_speed.py` | the memory of the window and its engines at rest, the instructions for a picture, and that at rest the loop stands still and draws nothing: with a document, an open search, a list and two tabs. It also tells the size of the program. Its limits are some way above what was measured on 29 December 2026 | in `check.sh` |
| `check_annotations.py` | adding, changing and deleting on copies of PDFs, and copies with what is not saved, with MuPDF, PDFium and qpdf as judges, and kills the reader in the middle of both | in `check.sh`, if saving, annotations or the engine are not as in `main`, and before a release |
| `check_references.py` | where references lead, against the links of the files, with PyMuPDF as judge: a measurement, to be compared with the one of before | after a change to `mention`, `target` or `reference` |

`package.sh` builds the application and checks that it needs nothing outside of itself; its icon is drawn from `assets/icon.svg`, and from `assets/icon-small.svg` at 16 and 32 pixels. `shrink_icons.py` writes the pixels of icons again in half the bytes. `install.sh` puts it into `/Applications`. `disk_image.sh` puts it into the image for a release, and compares what is in there with the build.
