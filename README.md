<div align="center">

<img src="docs/images/icon.png" alt="Tern's icon: a white tern on a violet folder" width="128">

# Tern

**A fast file explorer for the Mac that looks and works the way you like.**

Opens in about 0.3 seconds, copies 20,000 small files in about 1.4 seconds, and starts at 36 MB of memory.<br>
Thirteen color themes you can change down to the last color.<br>
Tabs, split view, five ways to look at a folder, previews that take the shape of your files,<br>
and a right-click menu that opens files with your own apps and commands.<br>
Native Swift. No accounts, no ads, no telemetry.

[**Download**](https://github.com/harishkr-git/tern/releases/latest) · [Themes](#thirteen-color-themes) · [Speed](#fast-and-light) · [Features](#features) · [Shortcuts](#shortcuts) · [Build it yourself](#build-it-yourself)

macOS 14 or later · Apple silicon and Intel

<img src="docs/images/themes.gif" alt="The same Tern window in thirteen color themes, one after the other" width="900">

</div>

## Install

1. Get **Tern.dmg** from the [latest release](https://github.com/harishkr-git/tern/releases/latest), open it and drag Tern to Applications. (**Tern.app.zip** holds the same app without the disk image.)
2. Open Tern. The first time, macOS says it can't check the app, because Tern isn't notarized by Apple.
3. Open **System Settings › Privacy & Security**, scroll down and click **Open Anyway**. You do this once.

If you'd rather not, [build it yourself](#build-it-yourself); that takes one command.

macOS asks before Tern may read Desktop, Documents and Downloads. The Trash and other apps' data stay hidden until you turn Tern on under Privacy & Security › Full Disk Access.

## Fast and light

Tern is written in Swift with Apple's own frameworks and nothing else: no web browser hidden inside, no background helper.

| | |
| --- | --- |
| **About 0.3 s** | from starting Tern to its window on screen |
| **Under 0.1 s** | to read and sort a folder of 20,000 files |
| **About 0.4 s** | to open a folder of 100,000 files |
| **36 MB** | of memory just after opening, on Home |
| **About 80 MB** | with 30 tabs open, each on a folder of 2,000 files |
| **Next to no processor time** | while you aren't using it: 0.01 s in 20 seconds |
| **About 7 MB** | to download |

### Copying at full speed

| | |
| --- | --- |
| **Under 0.01 s** | to copy a 5 GB file on the same disk |
| **About 1.4 s** | to copy 20,000 small files on the same disk |
| **Under 15 MB** | of extra memory while copying, for one 5 GB file or 20,000 small ones |

On the same disk, Tern uses the Mac's own way of copying without writing the data a second time, so even a huge file is there at once and takes up no extra space until you change it. It also copies several files at the same time, which is what makes folders full of small files quick. To another disk, the speed of the disks decides.

Several copy jobs can run at once, each with pause and cancel, while you keep working.

Measured with version 0.3.0 on a Mac with an Apple M5 and 16 GB of memory, running macOS 26, on its built-in disk. Older Macs take longer, and so do network drives and external disks.

Tern is careful with your Mac in other ways too. It counts a folder's size only when you select the folder, and asks before starting on the ones that take long.

## Thirteen color themes

Not just another accent color: each theme has its own sidebar, icons, bars and way of showing the selected file. Pick one in **Settings › Theme and color**.

| | | |
| --- | --- | --- |
| **Arctic Tern**<br>the app's own bird: pearl grey, a black cap and a coral-red bill<br><img src="docs/images/color-arctic-tern.jpg" alt="Arctic Tern theme"> | **Glacier**<br>ice brushed into sky blue, over dark pine<br><img src="docs/images/color-glacier.jpg" alt="Glacier theme"> | **Kingfisher**<br>feather blue fading into river black, with burnt-orange folders<br><img src="docs/images/color-kingfisher.jpg" alt="Kingfisher theme"> |
| **Verdigris**<br>bright copper on a century of green patina<br><img src="docs/images/color-verdigris.jpg" alt="Verdigris theme"> | **Riso Print**<br>pink and blue print inks, one of them slightly out of place<br><img src="docs/images/color-riso-print.jpg" alt="Riso Print theme"> | **Oil Slick**<br>all asphalt, until you select something<br><img src="docs/images/color-oil-slick.jpg" alt="Oil Slick theme"> |
| **Cyanotype**<br>blueprint paper, a drafting grid and a yellow pencil<br><img src="docs/images/color-cyanotype.jpg" alt="Cyanotype theme"> | **Dragonfruit**<br>hot-pink skin, white flesh, black seeds and a little lime<br><img src="docs/images/color-dragonfruit.jpg" alt="Dragonfruit theme"> | **Saffron Plum**<br>aubergine, saffron and a cold sip of mint<br><img src="docs/images/color-saffron-plum.jpg" alt="Saffron Plum theme"> |
| **Matcha Strawberry**<br>green melting through milk into strawberry<br><img src="docs/images/color-matcha-strawberry.jpg" alt="Matcha Strawberry theme"> | **Mariana**<br>a sidebar that sinks to the deep sea, where files glow<br><img src="docs/images/color-mariana.jpg" alt="Mariana theme"> | **Night Market**<br>painted signs in the rain, with torn edges<br><img src="docs/images/color-night-market.jpg" alt="Night Market theme"> |

**Skylight**, the thirteenth, follows your Mac's clock through the day:

| Dawn | Day | Dusk | Night |
| --- | --- | --- | --- |
| <img src="docs/images/color-skylight-dawn.jpg" alt="Skylight at dawn"> | <img src="docs/images/color-skylight-day.jpg" alt="Skylight at day"> | <img src="docs/images/color-skylight-dusk.jpg" alt="Skylight at dusk"> | <img src="docs/images/color-skylight-night.jpg" alt="Skylight at night"> |

Prefer it plain? **Light**, **dark** and **dark gray** come with seven accent colors, and Tern can follow your Mac's own setting.

### Change every color

Every theme can be changed in place: the sidebar from top to bottom, the top bar and the **bottom bar**, the page, the text, folders and each kind of file. Use the color picker or type a hex code. Add a pattern, or make the **icons glow**. If a color makes text hard to read, Tern says so and offers to fix it, and **Reset to Default** brings the original back.

| | |
| --- | --- |
| **Every color, with its code**<br><img src="docs/images/customize.jpg" alt="The color settings of the Mariana theme, with hex codes, the Ember selection style and the switch for glowing icons"> | **The same theme, made your own**<br><img src="docs/images/customized.jpg" alt="Mariana with a purple sidebar, an ember selection, glowing icons and an orange bottom bar"> |

### Sixteen ways to select a file

From a soft highlight to embers, flames, burnt paper, northern lights, a breaking wave, a neon tube and a ticket stub. Any style works with any theme, in its own colors or the theme's.

<img src="docs/images/styles.jpg" alt="The sixteen selection styles: Soft, Solid, Outlined, Torn edges, Brushed, Misprint, Ember, Flames, Burnt paper, Aurora, Breaking wave, Highlighter, Stitched patch, Neon tube, Pixels and Ticket stub" width="900">

### A landscape behind it

Put one of **seventeen landscapes** that come with Tern, or a picture of your own, behind the sidebar and the top bar. Or keep the theme's colors, a tint, or a blur of what's behind the window.

| | |
| --- | --- |
| <img src="docs/images/wallpaper.jpg" alt="Glacier with a mountain landscape behind the sidebar"> | <img src="docs/images/theme-picture.jpg" alt="Light theme with a picture behind the sidebar and a pink accent"> |
| <img src="docs/images/theme-dark.jpg" alt="Dark theme"> | <img src="docs/images/theme-gray.jpg" alt="Dark gray theme with an orange accent"> |

## Features

### Previews that fit the file

Press **Space**. The Quick Look window takes the shape of what's in it: photos without bars, a short note in a small window, code, tables, Markdown, songs with a play bar, films, and archives as a list of what's inside. The arrow keys go on to the next file, and double-clicking or pinching zooms a picture.

<img src="docs/images/quick-look.gif" alt="Quick Look going through a photo, a Markdown page, a table, code, a song, a film, an archive and a note, changing size for each" width="900">

### Every command, a few letters away

Press **⇧⌘P** and type part of a command's name: "sp" finds Split View, and other words work too, such as "zip" for Compress. Return runs it. Before you type, the palette shows the commands you used last, those for the selected file, and the apps and commands you added yourself.

| | |
| --- | --- |
| <img src="docs/images/palette.jpg" alt="The command palette over a folder, with recently used commands, commands for the selected picture and added apps"> | <img src="docs/images/palette-dark.jpg" alt="The command palette in the dark theme, listing the commands that match the letters co"> |

### Five views, remembered for each folder

Details, List, Icons, Columns and Photos. Each folder keeps its own view, sorting, grouping and columns. Photos shows only pictures and videos, and says how many other items the folder holds.

<img src="docs/images/icons.jpg" alt="Tern showing a folder of landscape pictures as large icons, with the sidebar on the left and details on the right" width="900">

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

For a single file, **Open with** in the same menu opens it in another app once, and remembers the apps you chose yourself for that kind of file. **Set default app…** picks the app for all files of its type on your Mac. For text files that no app claims, it offers your text editor.

### File work without the waiting

| | |
| --- | --- |
| **Several jobs at once**, each with pause and cancel<br><img src="docs/images/copying.jpg" alt="Two copy jobs running with progress bars"> | **Batch rename**, with counters, dates and find and replace, shown before you say yes<br><img src="docs/images/batch-rename.jpg" alt="Batch rename with a preview of the new names"> |
| **A shelf** to collect files from many folders, then copy or move them together<br><img src="docs/images/shelf.jpg" alt="The shelf in the sidebar holding three files"> | **A card for every file** when the pointer rests on it<br><img src="docs/images/info-card.jpg" alt="A small card under a picture with its type, size and date"> |

And also: undo and redo, zip, and extracting zip, 7z, tar and rar.

### Everything about a file or folder

Select something and the details pane shows its preview, size, dates and place. For a folder that includes **its real size and what's in it**. Apps show their size, and links say what they point to.

<img src="docs/images/folder-size.jpg" alt="A folder selected, with its size, number of files, dates and permissions in the details pane" width="900">

### Home, with what you opened last

Favorites, drives with the space left on them, and your recent files with previews. Show those as details, a list or icons, or hide them.

<img src="docs/images/home.jpg" alt="Home with favorites, drives and recently opened files" width="900">

### Your own layout

Click the pencil at the top and **drag the window into your own shape**: move, hide and show toolbar buttons and sidebar sections. They keep their full size while you drag, so you see where they will land.

Favorites take a name, icon and color of your choice. **Drag them to rearrange**; the others make room. They're also in the menu of Tern's Dock icon.

<img src="docs/images/layout-editor.jpg" alt="The layout editor, with handles on every sidebar section and badges on every toolbar button" width="900">

### The small things

- **One click or two.** Open files with a single click, as on Windows: resting the pointer selects, names are underlined, and the pointer turns into a hand over whatever a click will use. You set how long the pointer rests before it selects.
- **Behaves like a Mac app.** Double-click the top bar to enlarge the window or whatever your Mac is set to do, find the commands in the menu bar, and open your favorites from the Dock.
- **Downloads open in Tern.** Turn on “Use Tern for ‘Show in Finder’” in Settings › General, and that button in your browser and other apps opens the folder in Tern with the file selected. It’s off until you turn it on.
- **Letters find files.** Type a letter to go to the first name that starts with it, and press it again, as fast as you like, for the next one. Several letters spell a name.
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
| `⇧⌘P` | Command palette | | |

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
