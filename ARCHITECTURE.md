# Architecture

Stoker is one program with ten jobs, picked by its first argument in `app/main.blood`: the window, the icon in the menu bar (`menu`), the background helper (`helper`), an image build (`image`), one virtual machine (`machine`), one job in the macOS sandbox (`local`), the start of one runner (`light`), unlocking what a job left (`unlock`), what Stoker does inside a macOS machine (`guest`), and the installation of macOS (`install`).

## Packages

Each package may only use the ones above it, and the compiler checks this.

| Package | What lives there |
| --- | --- |
| `core` | Rules and records: what the owner chose, what the helper saw, which runners to start, and how numbers read. It declares no capabilities, so it cannot reach files, the network or the clock, and every rule can be tested. |
| `store` | The database: its versions, and every question that is asked of it. Its tests run on a database in memory. |
| `engine` | Everything outside the program: GitHub and GitLab, the virtual machines, the macOS sandbox, images, the Keychain and macOS. The helper's loop is here too. |
| `app` | The window and the menu bar. `menu.blood` is the icon and its panel, `model.blood` holds what it knows and what each click does, `shell.blood` the frame, `pages/` one file for each page, and `parts/` the pieces that pages share. |

`tests/` holds the stand-ins for GitHub and GitLab and the test of the updater, `scripts/` what builds, checks, installs and releases, and `assets/` the icon.

## Services and places

The helper's loop doesn't know that GitHub, GitLab or Linux exist. It asks two files in `engine`, and each passes the question on to one driver:

| File | What it stands for | Drivers |
| --- | --- | --- |
| `forge.blood` | A service that jobs come from: which jobs wait, signing a runner up and off, and how a job ended | `github.blood`, `gitlab.blood` |
| `sandbox.blood` | A place that a job runs in: starting it, looking at it, cancelling its job, and deleting it with everything in it | `linux.blood`, `macos.blood`, `local.blood` |

A driver is a namespace with the functions that its file matches on. To add one, write that namespace, add its name to `core.Service` or `core.Place`, and the compiler lists every question that it still has to answer.

A repository has an `id` that never changes and a `name` to show, because a project can be renamed. Its `connection` says which service it comes from, and each connection has its own token in the Keychain. Two services can give different jobs the same number, so `core.job_id` puts the connection in front of the number.

GitHub deletes a runner that had its job. GitLab doesn't, so the helper does, and it keeps those that it could not delete in `state.json` until it can.

## How the processes talk

The window, the menu bar and the helper only share files in `~/Library/Application Support/Stoker`.

- `stoker.db` holds what is kept for good: the settings, the repositories, and every finished job with its steps. The window writes the settings, and the helper writes the jobs. The newest 200 jobs also keep their CPU and memory samples, and their logs in `logs/`.
- `state.json` holds what is true now, such as the runners and the waiting jobs. The helper writes it every few seconds, and every second while a job runs, and nothing is lost when it is deleted.
- What Stoker takes of the whole Mac is measured by the window and the menu bar themselves, every second while they are open. `state.json` only has what the helper saw before that.
- The window writes one file in `orders/` for each request to the helper.
- The menu bar writes `page` to have the window open at that page.
- An image build writes how far it is in `images/`.
- A machine is a folder in `machines/`. Its process holds a lock on the `held` file there for as long as it lives, so the helper can find it again after a restart.
- The start of a runner writes how far it is in `start.json` in that folder.

## Graphs that move

The graphs of the Mac and of running jobs glide in the window. They are drawn on a scale of time, 12 times a second, by Blood on the GPU. The rest of what the window shows is read once a second. Each graph runs a second or three behind, so that its next point is known before it comes into view. Nothing glides while the window is covered or macOS is asked for less motion.

## The menu bar

`native/menu.m` puts the icon there and `native/panel.m` draws the panel under it. `menu.blood` decides what both say and what a click does. Blood's own `ui` package draws with the GPU, for which macOS gives a program over 100 MB for as long as it draws every second, so the panel is painted without it. Its graphs are painted once a second too, and macOS slides the pictures. The menu bar runs as a process of its own, so that the window can be closed and its memory freed. It ships as an app inside the app, `Contents/Helpers/Stoker.app`. If it were the same app, macOS would take Stoker for open and never show the window.

The helper starts it, and starts it again if it stops. It ends by itself when the setting is turned off, a new version takes its place, or Stoker is uninstalled.

## The database

`stoker.db` is a normal SQLite file, read and written by Blood's own `sql.sqlite` package. `store/migrations.blood` lists its versions. Whichever process starts first brings an old file to the newest version, one step at a time, after it copies the file to `stoker.db.before-<version>`. Each step is kept whole or not at all, and a step that changed after it ran is refused.

To change the shape, add a migration at the end of the list and raise `NEWEST`. Never edit one that was released. A copy of Stoker that is older than the database stops and says so.

## How it updates itself

The helper asks GitHub for the newest release once an hour. It downloads a later version to `update/`, and offers it only when the checksum matches, the same developer signed it, and it starts and gives the right version. **Restart to update** swaps the two apps. The helper sees that its file changed and stops, macOS starts the new one, and the window opens again. Machines are processes of their own, so running jobs carry on.

## The life of a job

1. The helper asks GitHub which jobs wait for the `stoker` or `stoker-macos` label.
2. `core.plan` answers which runners to start and which to let go.
3. The engine copies the repository's image, or the one that all macOS machines share, which takes no space until something is written, and starts a machine from the copy.
4. A process of its own (`light`) registers the machine with GitHub for one job and starts the runner in it, so the helper never waits for a machine to boot.
5. The runner says that it has a job, and GitHub says which one. While it runs, the helper reads its CPU, memory and log.
6. When the runner ends, the machine is deleted and the next one starts. Only then does the helper ask how the job ended and save its log.

## macOS machines

A job with the `stoker-macos` label gets a copy of macOS to itself. Apple allows two of them at a time on one Mac, so `core.plan` never asks for a third. All repositories share one image, because an image with Xcode takes over 30 GB. For the same reason the runner is not in the image: each machine gets the newest one from `tools/` when it starts.

`macos_image.blood` prepares the image in two layers, both in `macos/`:

1. `clean/` is macOS as Apple ships it, with the user that jobs run as. Stoker writes two files to the new disk before it starts for the first time: one skips macOS's questions, and the other starts `stoker guest`, which does the rest from inside.
2. `ready/` is a copy of that with the Mac's Xcode, Homebrew and what the owner's script installs. Jobs get copies of this one.

A new Xcode or a changed script only makes the second layer again. **Prepare again** also makes the first one again if Apple has a newer macOS. The image that is there stays in use until the new one is ready.

The window asks before a first setup starts, and says what it costs. The helper stops that setup as soon as no repository wants virtual machines, and deletes all of it. A later one stops with the order `StopBuild`, and the image from before is used again. `stop_macos_build` ends the build with every process that it started.

A macOS machine has no network. Its network card leads nowhere, and `stoker guest`, which macOS starts inside the machine, offers a proxy there. Each connection goes over a virtual socket to `door.blood` on the Mac, which looks up the name itself and connects only to addresses on the internet. So a job reaches neither the Mac nor the local network, and also not when it becomes root. macOS and most programs use the proxy by themselves. A program that ignores it has no connection.

The runner starts in the session of the user that macOS logs in, because signing and opening windows only work there.

## The macOS sandbox

Each repository says where its `stoker-macos` jobs run: in a macOS machine, or in the place `MacSandbox`, which needs no image. There a job runs on the Mac itself, as the user, but in Apple's sandbox. `local.blood` has the rules, and each part closes one way out:

- **Files.** The job has a folder of its own, `/Users/Shared/Stoker-<user>/<runner>`, with its own home and temporary folder. It writes almost nowhere else, and cannot read the homes of people.
- **Network.** The rules open one port, to the same proxy that macOS machines use (`door.blood`). It only lets the job reach the internet and the server that the job came from.
- **Keychains.** macOS keeps which keychains are open for each security session, and signing needs the service that can close them all. So launchd starts every job in a session of its own.
- **Processes.** The rules carry a random name that only this job has. Stoker asks macOS which processes have it, so it also finds those that hide. The job gets its token only after Stoker has found it this way.

At the end, Stoker ends all of these processes and deletes the folder. The job may have locked files or left links to yours, so `unlock.m` opens what is locked and follows no link. The process that watches over a job (`local`) outlives the helper. When it is gone too, the next helper cleans up.

`hdiutil create -srcfolder` attaches the image that it makes, and the service for that could also eject your disks. So a job never gets it. In a job, `hdiutil` asks Stoker for the image, and Stoker runs Apple's `hdiutil` in a second sandbox. That one can attach images, but only open the volume with the image's name. `wish.blood` in `core` decides what a job may ask for.

One way stays open. `codesign` asks a service of macOS for Apple's timestamp, and a job can give that service another address. It can send a request to your network that way, but not read the answer.

## Downloads that are kept

`kept/` has one disk for each repository. Every Linux machine gets a copy of it as a second disk, with the folders of package managers and the runner's work folder on it, so that packages are linked instead of copied. The scripts `LIGHT` and `KEEP` in `engine/scripts.blood` list the folders.

After a job, its copy replaces the kept disk only if the job passed on the default branch and was started by a push, a schedule or by hand. GitHub says so, not the machine. A pull request therefore uses what is kept but cannot change it for others. When several jobs end together the first one counts, and the others add theirs on a later run.

A kept disk starts again from nothing past 6 GB. It is deleted with its repository, when the image is prepared again by hand, and when the Mac runs low on disk space.
