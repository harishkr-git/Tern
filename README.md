<div align="center">

# Tern

**A file explorer for the Mac that bends to the way you work.**

Tabs, split view, five ways to look at a folder, previews that take the shape of your files,<br>
and a right-click menu that opens files with your own apps and commands.<br>
Native Swift. No accounts, no ads, no telemetry.

[**Download**](https://github.com/harishkr-git/tern/releases/latest) · [Features](#features) · [Shortcuts](#shortcuts) · [Build it yourself](#build-it-yourself)

macOS 14 or later · Apple silicon and Intel

<img src="docs/images/icons.jpg" alt="Tern showing a folder of landscape pictures as large icons, with the sidebar on the left and details on the right" width="900">

</div>

## Install

1. Get **Tern.dmg** from the [latest release](https://github.com/harishkr-git/tern/releases/latest), open it and drag Tern to Applications. (**Tern.app.zip** holds the same app without the disk image.)
2. Open Tern. The first time, macOS says it can't check the app, because Tern isn't notarized by Apple.
3. Open **System Settings › Privacy & Security**, scroll down and click **Open Anyway**. You do this once.

If you'd rather not, [build it yourself](#build-it-yourself); that takes one command.

macOS asks before Tern may read Desktop, Documents and Downloads. The Trash and other apps' data stay hidden until you turn Tern on under Privacy & Security › Full Disk Access.

## Features

### Previews that fit the file

Press **Space**. The Quick Look window takes the shape of what's in it: photos without bars, a short note in a small window, code, tables, Markdown, songs with a play bar, films, and archives as a list of what's inside. The arrow keys go on to the next file, and double-clicking or pinching zooms a picture.

<img src="docs/images/quick-look.gif" alt="Quick Look going through a photo, a Markdown page, a table, code, a song, a film, an archive and a note, changing size for each" width="900">

### Five views, remembered for each folder

Details, List, Icons, Columns and Photos. Each folder keeps its own view, sorting, grouping and columns.

| | |
| --- | --- |
| **Photos**, a wall of pictures with a timeline<br><img src="docs/images/photos.jpg" alt="Photos view"> | **Columns**, to walk through folders<br><img src="docs/images/columns.jpg" alt="Columns view"> |
| **Details**, with everything about the file beside it<br><img src="docs/images/details.jpg" alt="Details view"> | **Grouped** by type, date, size or first letter<br><img src="docs/images/grouped.jpg" alt="Details view grouped by type"> |

### Two folders side by side

Split any tab in two. **Compare** marks what is newer, older or only on one side, and **Browse in sync** moves both panes together.

<img src="docs/images/split.jpg" alt="Two versions of a folder side by side, with files marked Newer, Older and Only here" width="900">

### Search that understands you

Results come as you type, in this folder or on the whole Mac. Combine words with filters:

<img src="docs/images/search.jpg" alt="Search for large images or Markdown files, with each result's folder beside its name" width="900">

| Type | To find |
| --- | --- |
| `budget 2026` | names with both words |
| `cat \| dog` | either word |
| `!draft` | names without it |
| `*.jp?g` | wildcards |
| `ext:pdf;docx` | file name extensions |
| `type:image` | image, video, audio, document, archive, code, app or folder |
| `size:>10mb`, `size:1mb..5mb` | sizes |
| `date:today`, `date:week`, `date:>2026-01` | when it was changed |
| `content:invoice` | text inside files |

Searching the whole Mac uses the Mac's Spotlight index, so places Spotlight leaves out aren't found there.

### Open files your way: add any app or command

The right-click menu is yours to fill. Add the apps and commands you use, and they are one right-click away on every file, folder and empty space. No config files, no scripts to install.

<img src="docs/images/menu.jpg" alt="Right-click menu on a file, with Open Terminal here, Open in Visual Studio Code and a command called Show space used" width="900">

- **Add an app.** Tern offers the editors and terminals it finds on your Mac, or you choose any other app. It opens all the files you selected, or the folder you're in when nothing is selected.
- **Add a command.** Anything you can type in Terminal. It runs in the folder you're in, or the one you right-clicked, and `"$@"` stands for the selected files.
- **Open Terminal here** is there from the start.

Go to **Settings › Right-click menu**, or right-click an empty space and choose **Customize this menu…**. Name the entries, put them in order, and switch them on and off.

<img src="docs/images/settings-menu.jpg" alt="The settings page where apps and commands are added, named and ordered" width="900">

Some commands to start with:

| Command | What it does |
| --- | --- |
| `open -a Preview "$@"` | opens the selected files in Preview, or any app you name |
| `nano "$@"` | edits the selected text files in Terminal |
| `du -sh "$@"` | shows how much space the selected files take |
| `shasum -a 256 "$@"` | shows checksums, to compare with a download page |
| `git status` | shows what changed in this project |

For a single file, **Open with** in the same menu opens it in another app once, or makes that app the default for all files of its type on your Mac.

### File work without the waiting

| | |
| --- | --- |
| **Several jobs at once**, each with pause and cancel<br><img src="docs/images/copying.jpg" alt="Two copy jobs running with progress bars"> | **Batch rename**, with counters, dates and find and replace, shown before you say yes<br><img src="docs/images/batch-rename.jpg" alt="Batch rename with a preview of the new names"> |
| **A shelf** to collect files from many folders, then copy or move them together<br><img src="docs/images/shelf.jpg" alt="The shelf in the sidebar holding three files"> | **A card for every file** when the pointer rests on it<br><img src="docs/images/info-card.jpg" alt="A small card under a picture with its type, size and date"> |

And also: undo and redo, zip, and extracting zip, 7z, tar and rar.

### Home, with what you opened last

Favorites, drives with the space left on them, and your recent files with previews. Show those as details, a list or icons, or hide them.

<img src="docs/images/home.jpg" alt="Home with favorites, drives and recently opened files" width="900">

### Make it yours

Light, dark and dark gray, with seven accent colors. Or one of **thirteen color themes**: Arctic Tern, Glacier, Kingfisher, Verdigris, Riso Print, Oil Slick, Cyanotype, Dragonfruit, Saffron Plum, Matcha Strawberry, Mariana, Night Market, and Skylight, which changes with the time of day.

Change any theme's colors, patterns and the way selected files look, with sixteen styles from a soft highlight to embers, flames, neon and a ticket stub. **Reset to default** brings the original back. Behind it all goes a blurred, plain or tinted background, one of the landscapes that come with Tern, or a picture of your own.

| | |
| --- | --- |
| <img src="docs/images/theme-dark.jpg" alt="Dark theme"> | <img src="docs/images/theme-gray.jpg" alt="Dark gray theme with an orange accent"> |
| <img src="docs/images/theme-picture.jpg" alt="Light theme with a picture behind the sidebar and a pink accent"> | <img src="docs/images/theme-tint.jpg" alt="Light theme tinted purple"> |

Click the pencil at the top and **drag the window into your own shape**: move, hide and show toolbar buttons and sidebar sections.

Favorites take a name, icon and color of your choice. **Drag them to rearrange**; the others make room. They're also in the menu of Tern's Dock icon.

<img src="docs/images/layout-editor.jpg" alt="The layout editor, with handles on every sidebar section and badges on every toolbar button" width="900">

### The small things

- **One click or two.** Open files with a single click, as on Windows: resting the pointer selects, names are underlined, and the pointer turns into a hand over whatever a click will use. You set how long the pointer rests before it selects.
- **Folder sizes.** Select a folder to see its size and what's in it. Folders that take long to count wait for a click on Calculate.
- **Tabs and workspaces.** Tern brings your tabs back when it starts, and saves a set of them under a name.
- **Servers.** Connect to Windows and Mac shares (smb), WebDAV, NFS and FTP.
- **Updates.** Once a day, when it starts, Tern asks GitHub whether there is a new version. It installs one only when you say so, and only if it's signed with Tern's own certificate. You can turn the daily check off in Settings › About.
- **Keyboard.** Nearly every command has a shortcut, and you can change them all in Settings.

## Shortcuts

| Keys | Does | Keys | Does |
| --- | --- | --- | --- |
| `Space` | Quick Look | `⌘F` | Search this folder |
| `⌘1` to `⌘5` | Details, List, Icons, Columns, Photos | `⇧⌘F` | Search this Mac |
| `⌘T` | New tab | `⌘L` | Type a folder's address |
| `⇧⌘T` | Reopen a closed tab | `⌘[` `⌘]` | Back, forward |
| `⌘\` | Split view | `⇧⌘A` | Add to the shelf |
| `⇧F2` | Batch rename | `⇧⌘.` | Show hidden files |

## Build it yourself

You need macOS 14 or later and Apple's command line tools (`xcode-select --install`). Tern uses Apple's own frameworks and nothing else.

```sh
git clone https://github.com/harishkr-git/tern.git
cd tern
./build.sh                     # makes dist/Tern.app and copies it to ~/Applications
open ~/Applications/Tern.app
```

`./release.sh` makes the disk image and zip for both Apple silicon and Intel. It needs Tern's signing certificate, which isn't in this repository; `build.sh` works without it, but a copy built that way doesn't install updates by itself.

### Checks

```sh
swift build
mkdir -p .scratch
.build/debug/Tern --self-test .scratch      # copying, moving, undo, archives, search
.build/debug/Tern --window-test .scratch    # keys and clicks in the real window
.build/debug/Tern --pointer-test .scratch   # only the hand pointer, over every control
```

They work in folders they make themselves, with their own Trash and clipboard. Set `TERN_DATA` to an empty folder to keep them away from your Tern settings too.

The pictures on this page come from `docs/pictures.sh`. It shows Tern with an invented home folder and invented drives, and the copy jobs are staged; the landscapes are drawn by `docs/make-demo.swift`.

## Credits

Tern's design and features follow [Arke](https://github.com/Koimsurai/Arke), a file explorer for Windows and Linux by Koimsurai, as Arke's public page shows them. Tern is separate work: it contains none of Arke's code, name or logo, and isn't made or endorsed by Arke's author.

## License

[MIT](LICENSE): use it, change it and share it, as long as the license text stays with it.
