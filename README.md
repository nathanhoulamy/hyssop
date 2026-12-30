<a href="https://hyssop.dev"><img src="docs/img/banner.png" width="1000" alt="Hyssop, a PDF reader for the Mac with real Vim motions. Its window shows a paper with one sentence selected."></a>

Hyssop is a keyboard-driven PDF reader for papers and textbooks, with real Vim motions. Move through the text by word, sentence and paragraph, and keep your highlights and notes in the PDF itself. It's free, open source and in public beta.

See it in action at **[hyssop.dev](https://hyssop.dev)**.

## Install

You need a Mac with Apple silicon and macOS 15 or later.

**Download**: get the `.dmg` from the [latest release](https://github.com/nathanhoulamy/hyssop/releases/latest), open it, and drag Hyssop into Applications.

**Homebrew**:

    brew install --cask nathanhoulamy/tap/hyssop

**First launch**: Hyssop isn't notarized by Apple, so macOS blocks it the first time. To allow it:

1. Open Hyssop and close the warning.
2. Go to **System Settings > Privacy & Security** and click **Open Anyway** next to Hyssop. The button is there for about an hour.

You may have to do this again after `brew upgrade`, or when you download a new version yourself.

**Updates**: choose **Hyssop > Check for Updates…**. Hyssop installs the new version and opens again with your tabs. If you have 0.1.2 or older, download the new version once, as above. With Homebrew, `brew upgrade --cask hyssop` works too.

### Build from source

You need Xcode's command line tools and [Blood](https://github.com/anomalyco/blood) 0.0.28. An app you build yourself opens without the warning.

    git clone https://github.com/nathanhoulamy/hyssop.git
    cd hyssop
    tools/install.sh

This builds Hyssop and puts it in `/Applications`. A copy you built can tell you about a new version, but not install it. To try it without installing:

    blood pkg fetch
    blood build reader.main -o build/hyssop
    build/hyssop FILE.pdf

## Getting started

Press `Cmd-o` to open a file, or `gf` to find any PDF on your Mac by typing part of its name. Press `g?` to see all keys. These are the ones you'll use most:

| Keys | |
|---|---|
| `j` `k` `Ctrl-d` `Ctrl-u` `gg` `G` | scroll, scroll half a page, go to the first or last page |
| `w` `)` `}` | move the cursor by word, sentence or paragraph; `b` `(` `{` move back |
| `/` `n` `N` | search as you type, next match, previous match |
| `v` `y` | select, copy; `yis` copies the current sentence |
| `s` `a` | highlight, add a note |
| `f` `gd` `Ctrl-o` | pick a link or reference by its letters, follow the one under the cursor, go back |
| `gO` | table of contents |
| `:w` `:q` | save highlights and notes, close the tab |

You can also use the mouse and the menus for most of this. See [all keys](docs/keys.md) and [settings, themes and the command line](docs/settings.md).

## Small and fast

| | Hyssop | Preview | Skim | Sioyek |
|---|---|---|---|---|
| Time to open a paper | 350 ms | 510 ms | 780 ms | 970 ms |
| Frames per second, scrolling with a key held down | 60 | 30 | 30 | 30 |
| Memory with ten documents open | 190 MB | 840 MB | 600 MB | 2740 MB |
| App size | 7 MB | part of macOS | 22 MB | 68 MB |

For comparison, PDF Expert is 229 MB and Acrobat 2.6 GB.

<details>
<summary>How this was measured</summary>

On 29 December 2026, on a MacBook Air (M4, 16 GB, 60 Hz) with macOS 27.3. The numbers are medians of 10 launches, 3 scrolling runs and 5 runs with ten documents. Opening is the time from a closed app to a sharp first page of a 15-page paper. Scrolling uses the fastest key repeat macOS offers.

With a trackpad, all four apps scroll at close to 60 frames per second, and Preview uses less processor time than Hyssop. Sioyek's Mac build is made for Intel and runs translated, so a native build may do better.

</details>

## Good to know

- **Saving**: Hyssop only changes a PDF when you save it. Highlights and notes are standard PDF annotations, so other apps can show them. If Hyssop crashes while saving, your original file stays intact.
- **Signed PDFs**: saving changes a signed PDF, so other apps will report that it was modified, and a certified PDF loses its certification. Hyssop asks you first. Use `:w copy.pdf` to save a copy instead.
- **Encrypted and damaged PDFs**: you can read them, but not save highlights or notes in them. Hyssop asks for a password when a PDF needs one, and never saves it to disk.
- **Privacy**: no account and no tracking, and your PDFs never leave your Mac. Hyssop goes online only when you choose **Check for Updates…**, to ask GitHub for the latest version and to download it if you want it. Each PDF is read in its own sandbox, without network access.
- **Customization**: themes and keys are text files in `~/.config/hyssop`. An AI agent can set them up for you: tell it to start with `hyssop guide`. If you didn't use Homebrew, click **Install** next to **Command-line tool** in Settings first.
- **Not supported yet**: filling in forms, signing, editing text or pages, and searching scans that have no text.
- **Uninstall**: with Homebrew, run `brew uninstall --zap hyssop`. Otherwise, delete the app, `~/.config/hyssop` and the `hyssop` link in `/usr/local/bin` or `~/.local/bin`, then run `defaults delete org.hyssop.Hyssop`.

Hyssop is young, so keep a backup of PDFs that matter to you. If something goes wrong, please [open an issue](https://github.com/nathanhoulamy/hyssop/issues).

## Contributing

Hyssop is written in Blood and uses the PDF engine [sanguina](https://github.com/rafadc/sanguina). Start with [CONTRIBUTING.md](CONTRIBUTING.md) for how the code is organized and tested. [AGENTS.md](AGENTS.md) is a shorter introduction for coding agents.

## License

[MIT](LICENSE). Third-party licenses are listed in [THIRD-PARTY-NOTICES.md](THIRD-PARTY-NOTICES.md).
