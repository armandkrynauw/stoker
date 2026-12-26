# Architecture

Stoker is one program with four jobs, picked by its first argument in `app/main.blood`: the window, the background helper (`helper`), an image build (`image`) and one Linux machine (`machine`).

## Packages

Each package may only use the ones above it, and the compiler checks this.

| Package | What lives there |
| --- | --- |
| `core` | Rules and records: what the owner chose, what the helper saw, which runners to start, and how numbers read. It declares no capabilities, so it cannot reach files, the network or the clock, and every rule can be tested. |
| `store` | The database: its versions, and every question that is asked of it. Its tests run on a database in memory. |
| `engine` | Everything outside the program: GitHub, the Linux machines, images, the Keychain and macOS. The helper's loop is here too. |
| `app` | The window. `model.blood` holds what it knows and what each click does, `shell.blood` the frame, `pages/` one file for each page, and `parts/` the pieces that pages share. |

`tests/` holds the stand-in for GitHub and the test of the updater, `scripts/` what builds, checks, installs and releases, and `assets/` the icon.

## How the processes talk

The window and the helper only share files in `~/Library/Application Support/Stoker`.

- `stoker.db` holds what is kept for good: the settings, the repositories, and every finished job with its steps. The window writes the settings, and the helper writes the jobs. The newest 200 jobs also keep their CPU and memory samples, and their logs in `logs/`.
- `state.json` holds what is true now, such as the runners and the waiting jobs. The helper writes it every few seconds, and nothing is lost when it is deleted.
- The window writes one file in `orders/` for each request to the helper.
- An image build writes how far it is in `images/`.
- A machine is a folder in `machines/`. Its process holds a lock on the `held` file there for as long as it lives, so the helper can find it again after a restart.

## The database

`stoker.db` is a normal SQLite file, read and written by Blood's own `sql.sqlite` package. `store/migrations.blood` lists its versions. Whichever process starts first brings an old file to the newest version, one step at a time, after it copies the file to `stoker.db.before-<version>`. Each step is kept whole or not at all, and a step that changed after it ran is refused.

To change the shape, add a migration at the end of the list and raise `NEWEST`. Never edit one that was released. A copy of Stoker that is older than the database stops and says so.

## How it updates itself

The helper asks GitHub for the newest release once an hour. It downloads a later version to `update/`, and offers it only when the checksum matches, the same developer signed it, and it starts and gives the right version. **Restart to update** swaps the two apps. The helper sees that its file changed and stops, macOS starts the new one, and the window opens again. Linux machines are processes of their own, so running jobs carry on.

## The life of a job

1. The helper asks GitHub which jobs wait for the `stoker` label.
2. `core.plan` answers which runners to start and which to let go.
3. The engine copies the repository's image, which takes no space until something is written, and starts a machine from the copy.
4. The machine registers with GitHub for one job. While it runs, the helper reads its CPU, memory and log.
5. When the runner ends, the machine is deleted.

## The network of a job

A job's machine has no network card, so nothing inside it decides what it reaches. The only way out is a virtual socket to its own process on the Mac.

- Inside, rules in `/opt/stoker/ways` send every TCP connection and every question about a name, from the machine and from its containers, to a small program, `engine/way_out.blood`. It opens a virtual socket for each one and says where it should go. The rules only make this invisible to programs. A job that removes them loses its network.
- On the Mac, `serve` in `engine/native/machine.m` reads the address, refuses it or connects. It only takes IPv4 addresses, never names, so a public name with a private address is refused like the address itself. `outside` refuses private and reserved addresses, the Mac's own, and any on a network the Mac is part of.
- Names are looked up by the Mac, with the DNS servers it uses itself.

A connection opens at once inside the machine, before the Mac has made it. When that then fails, the program sees a reset instead of a refusal or a timeout.

The machine that prepares an image has a normal network card, because it only runs Stoker's scripts and the owner's.

## Downloads that are kept

`kept/` has one disk for each repository. Every machine gets a copy of it as a second disk, with the folders of package managers and the runner's work folder on it, so that packages are linked instead of copied. The scripts `LIGHT` and `KEEP` in `engine/scripts.blood` list the folders.

After a job, its copy replaces the kept disk only if the job passed on the default branch and was started by a push, a schedule or by hand. GitHub says so, not the machine. A pull request therefore uses what is kept but cannot change it for others. When several jobs end together the first one counts, and the others add theirs on a later run.

A kept disk starts again from nothing past 6 GB. It is deleted with its repository, when the image is prepared again by hand, and when the Mac runs low on disk space.
