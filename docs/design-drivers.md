# Design: more services, more kinds of machine

**Status:** proposed. Nothing here is built yet. When it is, `ARCHITECTURE.md` takes over and this file goes.

Stoker runs GitHub jobs in Linux machines on a Mac. This design lets a job come from GitHub or GitLab, and run in Linux or on macOS. A third of either should cost one new driver, and no change to the rules, the helper's loop, or the pages.

## Three things that can be swapped

| Interface | It answers | Now | Next | Later |
| --- | --- | --- | --- | --- |
| `Forge` | Which jobs wait, and how does a runner sign up? | GitHub | GitLab | |
| `Sandbox` | Where does a job run, and how is it cleaned up? | Linux (VM) | macOS (Local) | macOS (VM) |
| `Host` | What can this computer spare, and where do secrets go? | Mac | | Linux |

`Forge` and `Sandbox` are names for the code. People see "GitHub", "GitLab", "Linux" and "macOS". I prefer them to "Version Control" and "Machines": Stoker never touches version control, and macOS (Local) is not a machine.

Each interface is a Blood `service` with one `layer` for each driver. One `match` in `engine` picks the layer. A test of this shape passes, with two drivers working in the same process. There is no plugin system.

### Forge

I compared two shapes.

- **One call for each question the helper asks today**, such as `jobs_open`, `job_had_by`, `job_now` and `passed_on_main`. The move is small, but these questions follow GitHub's API. GitLab answers most of them in one call.
- **One look at a project**, which answers with everything the plan needs. Each driver decides how many calls that takes. **I recommend this one.**

| Operation | Answer |
| --- | --- |
| `account()` | The projects that the token reaches, and when the token ends |
| `look(project, runners)` | Jobs that wait, with their kind of sandbox, and which runner has which job |
| `ended(project, runner)` | The finished job with its steps, and whether its downloads may be kept |
| `sign_up(project, sandbox, name)` | A ticket: the runner's id, and the script, secret and program that start it |
| `sign_off(project, runner)` | Fails if the runner has just taken a job |
| `save_log(project, job, path)` | |

The ticket keeps the two sides apart. A sandbox runs the ticket's script and never learns which service wrote it. A forge gets the sandbox's system and processor, and never learns how it is made.

### Sandbox

- **"Run this ticket until it ends."** Small, but image builds, live CPU readings and kept downloads each need a way in too, so it grows back.
- **A place that runs scripts**, which is what `engine/machines.blood` already is. **I recommend this one.**

| Operation | What it does |
| --- | --- |
| `start(name, project, size)` | Makes the place and starts it, without waiting |
| `run(name, script, input)` | Runs a script inside and answers what it printed |
| `usage(name)` | CPU and memory |
| `all()` | Every place that Stoker made, and whether it is alive |
| `remove(name)` | Ends everything in it and deletes it |

### What differs is data

Code outside a driver never checks a driver's name. It reads facts:

- **A sandbox says** its system and processor, whether it needs an image, whether it can keep downloads, whether its size is a limit or a guess, how many can run at once, and whether it is a separate machine.
- **A forge says** its words ("workflow" or "pipeline"), its token page, how a token looks, and what a minute costs there.

An operation that a driver lacks fails with a typed `Unsupported`. One set of tests runs against every driver and its fake.

## GitLab

It works. I ran GitLab 19.7 in a throwaway machine, with a private project inside nested groups.

- Each job gets a runner of its own, through `gitlab-runner run-single --max-builds 1`. GitLab puts its custom executor, the other way to do this, in maintenance mode.
- A plain job, a job with `image:` and a Redis service, and a failing job with artifacts all behaved. The first two took 20 and 16 seconds.
- A token with `read_api` and `create_runner` can list the jobs and create the runners.
- **Not tested:** deleting the runner afterwards. GitLab's documentation says that the runner's own token is enough. This is the first thing to prove when we build the driver, because every job would otherwise leave a runner behind.

A self-managed GitLab can have a private address, which the network fence of a Linux machine blocks today. The driver gives its server's address, and the fence opens for that address only.

## macOS (Local)

A job runs on the Mac itself, inside Apple's `sandbox-exec`. There is nothing to download. It gets a folder of its own as its home, and uses the Mac's Xcode and Homebrew without being able to change them.

I ran it with real GitLab jobs. One downloaded Blood, then compiled, signed and uploaded a program in 21 seconds. The other tried to get out:

| A job cannot | A job still can |
| --- | --- |
| Read or change your home folder, SSH keys, or other disks | Use the internet, **and everything on your local network** |
| Write anywhere outside its folder | **Reach servers on `localhost`**, such as a development database |
| Read your login keychain or clipboard | Read what every user can, such as `/Applications` |
| See, read or stop your programs | See your user name |
| Open apps, script them, or take screenshots | Use all of the CPU and memory |
| Use `sudo`, `cron`, `launchd` or Docker | |

**Nothing stays behind.** A job started a process that hides from its parent. Stoker found and ended it, then deleted the folder. Each job's sandbox carries a random name, and Stoker ends only processes that carry it. An earlier version looked for processes with a *similar* sandbox and also ended five of macOS's own services, so an exact name is a rule and gets a test.

What it costs:

- It is weaker than a virtual machine. A bug in macOS, or a program that trusts everyone on `localhost`, is a way out. **Use it only for code you trust.**
- Apple calls `sandbox-exec` deprecated, and the call that finds a job's processes is undocumented. A macOS update can break either. Stoker then has to refuse to start the job, never run it unprotected.
- Tools that make a sandbox of their own fail in it. Swift packages need `--disable-sandbox`. I have not tried simulators or `xcodebuild test`.
- A job could not add a password to a keychain of its own, so signing with a certificate probably fails. Ad hoc signing works.
- GitHub's runner starts and reaches GitHub, but I have not run a GitHub job in it. It needs macOS's keychain service, and I have not checked whether a job can use that to lock your keychain.
- GitHub's runner must be able to list every folder above its own. Jobs therefore live in `/Users/Shared/Stoker`, closed to other users, and not in your home folder.

**macOS (VM) waits.** Apple's framework cannot start the installed macOS in isolation, so a macOS machine needs its own copy, a 20 GB download. Apple also allows only two at once; a third refused to start here. It fits behind `Sandbox` when you want it.

## How a job asks for macOS

| Label or tag | Runs in |
| --- | --- |
| `stoker` | Linux, as today |
| `stoker-macos` | macOS |

Whether `stoker-macos` means Local or VM is a setting of the project, so a workflow does not change when you switch.

| | Linux | macOS (Local) |
| --- | --- | --- |
| GitHub `container:` | As today | GitHub's runner refuses it |
| GitLab `image:` | Runs in that image. Without one, a default image. | Ignored, because the job runs in a plain shell |

A setup script changes the Linux machine, but GitLab jobs run in a container inside it, so its tools do not reach them. The page of a GitLab project says to use `image:` instead.

## What changes on disk

Today a project is known by `owner/name`. That breaks with GitLab's nested groups, two servers, and renames. Migration 4 only adds:

- **`connections`**: the service, its server, and the Keychain account that has its token. The first row is GitHub with the account `github`, so the token stays where it is.
- **`projects`**: Stoker's own id, the connection, the service's id, the current name, and the folder name. Existing projects keep their folder names, so no image is built again.
- **`runner_settings`**: size and ready runners for each project and kind of sandbox.
- **New columns in `jobs`**: project, service's id, run, and kind of sandbox. The helper stops splitting GitHub's addresses to find a run. Old jobs keep their ids, so their logs still open.

`state.json` can be deleted at any time, so it needs no migration. Runners that are busy during the update must survive it, so the new helper reads the old fields once. The update test covers that.

## The window

It stays the size it is. There are no new pages.

- **Settings** lists connections in place of the one GitHub token. Each has its token's state and end date.
- **Finder** shows projects from all connections in one list. The server's name appears only when two connections would look the same.
- **A project's page** gets a **macOS** switch, off at first, with one sentence about what it can reach.
- **Runners and jobs** say "Linux" or "macOS" only when you use both.
- **Money saved** counts only jobs from a service that has a price.

## Stoker on a Linux computer

Not built now. These are the parts that need macOS today:

| Part | On the Mac | On Linux | Boundary |
| --- | --- | --- | --- |
| Machines | Virtualization framework | KVM | `Sandbox` |
| Copies that take no space | `cp -c` on APFS | Reflinks on Btrfs or XFS, or overlay disks | `Sandbox` |
| Secrets | Keychain | A file that only its user can read | `Host` |
| Battery, memory, free disk, CPU | `pmset`, `sysctl`, `usage.m` | `/sys`, `/proc` | `Host` |
| Staying awake | `caffeinate` | `systemd-inhibit` | `Host` |
| Starting at login | launchd | A systemd user service | Install script |
| Updates and signing | `codesign`, `ditto` | A package or checksum | Its own driver, when needed |
| Window, menu bar, opening links | AppKit | None | Stays in `app` |
| Install paths | `~/Library`, `/Applications` | `~/.local` | `Host` |

- `Host` has only what the helper calls. Everything only the window needs stays in `app`, so the helper works without a screen.
- A Linux user would get a server without a window. That needs a small command line: connect, add a project, status, and logs. It would write the same database as the window.
- A sandbox reports its processor, so nothing outside a driver assumes ARM64.
- `core` and `store` already pass `blood check` on ARM64 Linux, and all 23 tests of `core` pass there. The database tests need Clang and have not run there, and nothing has run on x86-64. A CI job for them is cheap and keeps it so.

## Order of work

Each step is one pull request that leaves Stoker working.

1. Upgrade Blood from 0.0.23 to 0.0.26. The README and `Info.plist` promise macOS 14, but the program needs 15, so correct that too.
2. Add the Linux check of `core` and `store` to CI.
3. Add migration 4 and use project ids everywhere. Test it on an old database.
4. Move Linux machines behind `Sandbox`, and the Mac behind `Host`. Nothing changes for users.
5. Move GitHub behind `Forge`. Nothing changes for users.
6. Add GitLab with Linux machines, starting with deleting runners.
7. Add macOS (Local) for both services.

## Decisions for the owner

| Question | Recommendation |
| --- | --- |
| Are the two shapes and the names right? | Yes, as above |
| Who may use macOS (Local)? | Off for each project until you switch it on, and never offered for public repositories, where a stranger's pull request could run |
| Is an open local network and `localhost` acceptable for it? | Yes, for code you trust. A separate macOS user for jobs would protect files better, but needs your administrator password once. |
| Are `stoker` and `stoker-macos` the right labels? | Yes |
| GitLab first, or macOS (Local) first? | GitLab. If you need macOS sooner, steps 6 and 7 can swap. |
| Move to Conventional Commits? | Yes, from step 1 |
