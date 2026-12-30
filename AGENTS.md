# Hyssop, for agents and new people

A keyboard-driven PDF reader for macOS, written in Blood 0.0.25. `README.md` says what it does, `docs/` has all keys, settings and themes, `CONTRIBUTING.md` has the table of all modules and the rules for the code. This file is the short way in.

## Two processes from one binary, and a third for printing

- The **window** (`window.blood`) draws, takes keys and owns the files. It never looks into a PDF.
- The **engine** (`--engine FILE`, `engine.blood` with `vendor/sanguina`) parses one PDF in a sandbox. There is one for each tab.
- For a print, `--on-paper` in `printing.m` turns a copy of the document into the pages for the paper, with PDFKit in the sandbox of the engine. The panel is in the window, which hands the result to the printing system.

A key: `App.handle` → `App.key` in `window` → `Keymap.press` in `keymap`, which gives a `Command` → `App.act` for tabs, or `Session.perform` in `session`. If something of the document is missing, the session notes it in `wanted` and `pending`, the tab asks the engine, and `Session.resume` goes on when the answer is there.

A page: `Tab.next_request` in `tab` says what is needed most → `errands` hands it to the engine on a thread of its own → `engine` draws, `recolour` colours it and `packed` packs it → `pipe` carries it back and checks it → `Tab.take_answer` → `Sheets` in `sheets` keep it packed, and unpack the strips that are seen for the graphics card → `draw_pages` in `view`.

An update: `CheckForUpdates` in `menus` → `updates.m`, which asks GitHub, proves that the new version is signed with our certificate, and says when it is ready → `App.close_for_update` in `updates`, where the tabs close as at any end → `Updates.finish` puts it into the place of this one and starts it → `App.bring_back` in `tabs`.

The loop in `run` in `window` does all of this, one step after the other. Then it waits for an event, up to ten seconds if nothing is going on (`App.rests_for`): what changes without an event has to call `wake_window` of `documents.m`.

## Where to add

- **A key or an action**: `Action`, its name and its default key in `keymap`; its place and its words in `help`; what it does in `Session.perform`, or in `App.act` if it is about tabs. Then the tables in `docs/keys.md`. A test tells if the help lacks it.
- **A command of `:`**: `Order` and `order_of` in `prompt`, `App.obey` in `window`, and `help`.
- **A setting**: a row in `all_settings` and a field in `Preferences`, both in `preferences`, and its control in `settings.m` with the same name for what is stored. The command line, its help and the guide are made of the table. Tests tell if the three differ. Then the list in `docs/settings.md`.
- **An item of the menus**: `all_menus` in `menus`, with the action whose key it shows, and `App.offers` for when it is grey. A new key with Cmd goes into `help` and the tables in `docs/keys.md` as well; a test tells if the help lacks it.
- **A theme**: `BUNDLED` in `themes`. A test says whether all of it can be read.
- **A command of the terminal**: `Job` and `all_commands` in `usage`, and what it does in `commands`. Only for what could otherwise be done only in the application: a file is edited as a file, `guide` explains it and `check` checks it.
- **Something that floats over the pages**: its material, field, distances and radii come from `surface`, and its inks from `read_on` in `theme`, so that they can be read in every theme.
- **An icon to choose**: a PNG in `assets/icons`, made smaller with `tools/shrink_icons.py`.

## Build and check

    export PATH=$HOME/.blood/bin:$PATH
    blood check --all-errors                  # types and ownership
    blood lint app                            # says nothing when all is well
    blood test -k 'keymap:'                   # the tests of one module; `blood test app` for all of ours
    blood build reader.main -o build/hyssop
    tools/check.sh                            # everything that has to be right before a merge, one check after the other
    tools/check.sh menus                      # after a small change: types, lint, tests and one of the checks
    tools/check.sh --all                      # before a release: also what has not changed

On a Mac that is busy, tests with a time limit need `--timeout 300`. If saving, annotations or the engine have changed, `check.sh` needs `JUDGES=PYTHON`, one with pymupdf, pypdfium2, pikepdf and numpy. After a change to references there is one more program in `tools/` to run: the table in `CONTRIBUTING.md` says which.

## Rules that are never broken

- PDFs and all that comes out of them are untrusted. Only the engine parses them, and what it answers is checked in `pipe`. For a print `--on-paper` does so too, in the same sandbox, and the window hands on what comes out without looking into it.
- A PDF is only changed by saving, in `save`: at the end of a copy that takes its place. Checks work on copies.
- Checks never raise a dialog of the keychain: they sign with `Keychain` of `tools/trial.py`, never export a key, and give `codesign` and `security` a limit of seconds.
- Checks never show a window, take the keys, move the pointer or use the clipboard: somebody may be working on this Mac. So we use the hidden runs of `CONTRIBUTING.md`, one at a time, never `--bench`, never `open`, and never `build/hyssop` with only a file.
- Checks never touch the settings, keys and themes of the person: `HYSSOP_DEFAULTS=org.hyssop.check.WORD` and `XDG_CONFIG_HOME=FOLDER` give a run its own. Afterwards the domain is deleted.
- Only `updates.m` uses the network, and only after the reader has chosen it. What it gets is untrusted until our certificate has proven it, and nothing at run time can name another server or certificate. The private key of `packaging/certificate.pem` is only in the keychain and the backup of the maintainer.
- No code under the GPL or AGPL is read or ported. MuPDF and others serve only as judges from the outside.
- A claim about speed needs a measurement, before and after.
- Prose is plain, without em-dashes, and never says "this isn't X, it's Y".

## Lessons in Blood

- Bare parameters borrow; `mut` and `move` are written. One statement on a line, no `/* */`, no imports, no `;` but in an `extern service`.
- Names are unique in the whole namespace `reader`, private ones too. `copy` and `clone` are taken as names of methods.
- Empty and integer literals often need a type: `let x: Vec<u64> = []`, `let (a, b): (u64, u64) = (0, 0)`.
- A failure that does not matter is `x ?? ()` with a comment, or `Vec.try_remove(i)` and `Vec.try_pop()`. `let _ = try x` is a remark of the lint.
- `[str; N]` has no `contains`: a parameter `[str]` takes it, as in `is_among`.
- There are no patterns for slices. A trailing closure in a condition needs parentheses around the call, and so does a variant with fields.
- Closures that capture cannot be stored. Keys of `Map` and `Set` need `@derive(Hash)`.
- An `extern service` has to be in `needs {...}` of every function on the way to it, and in `provide {...}` of `main`.
- What only tests use is `priv fn`, or the lint takes it for something that was never wired in. What tests of several modules share is in `app/samples.blood`, where a method needs a trait for the same reason.

## Lessons from the hidden runs

- `(after N ms)` in what they print, and how many frames there are, depend on how busy the Mac is. The rest is the same in every run.
- To see that a change has changed nothing, we take the same picture with the program of before and compare the pixels.
- The first picture of the sheet of keys (`g?`) sometimes lacks letters. A second run settles it.
- `-AppleInterfaceStyle Dark` does nothing there: `defaults write DOMAIN theme dark` does.
