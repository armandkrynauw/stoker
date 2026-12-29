# Design: more services, more kinds of machine

**Status:** agreed, apart from two open decisions at the end. Nothing here is built yet. When it is, `ARCHITECTURE.md` takes over and this file goes.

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

### How it works

The macOS kernel checks what a process asks for, such as opening a file or a connection, against a list of rules. A process gets the list when it starts. It cannot drop it, and everything it starts has the same list.

1. **A folder.** Stoker makes one for the job in `/Users/Shared/Stoker`, closed to other users. The home, temporary files, caches and keychain of the job are all in it.
2. **A clean start.** The job gets none of your environment variables.
3. **The rules.** It writes only in its folder, apart from two kinds of temporary folder that Xcode insists on. It cannot read your home, and can talk only to a short list of macOS services, because a service works outside the sandbox and could do things for it.
4. **One door to the network.** See below.
5. **A mark.** The rules carry a random name for each job. Stoker finds and ends every process with that name, even one that hides from its parent, and then deletes the folder.

It shares the kernel, the user, the CPU and the memory with everything else on the Mac. That is the difference from a virtual machine.

### The network

The rules can close the network or open a port, but cannot tell your local network from the internet. So they close all of it except one port, where Stoker listens. Stoker looks up each address and passes on only public ones, and the project's own GitLab.

| From a job | Result |
| --- | --- |
| `https://example.com`, `git` over HTTPS | Works |
| A development server on `localhost`, straight or through the door | Refused |
| The same server through a public name for `127.0.0.1` | Refused |
| The router, straight or through the door | Refused |
| The internet without the door | Refused |

- `curl`, `git` and most package managers use the door, because they read `HTTPS_PROXY`. Programs that use Apple's own network code do not, and are offline.
- **`notarytool` is one of those.** A project that sends its app to Apple needs a switch that opens port 443. `localhost` and the router's port 80 stay closed, but a job can then reach HTTPS servers on the local network.
- Tests that start a server of their own need a fixed port that Stoker opens for them. A random one is refused.

### Building and signing an app

With the network closed, a job archived an app with Xcode, signed it with a certificate in a keychain of its own, and got Apple's timestamp. That took 7 seconds. The certificate comes from the CI variables of the project, as on any other runner. A job cannot use the certificates in your own keychain.

`notarytool` reached Apple with port 443 open, and Apple refused the made-up key that I gave it. Nothing has been notarized.

### What it costs

- **It is weaker than a virtual machine.** A bug in macOS is a way out. Use it only for code you trust.
- Apple calls `sandbox-exec` deprecated, and the call that finds the processes of a job is undocumented. A macOS update can break either. Stoker then refuses to start the job, and never runs it unprotected.
- Tools that make a sandbox of their own fail in it. `swift build` needs `--disable-sandbox`. Simulators do not work, and `xcodebuild test` is not proven.
- A job can use all of the CPU and memory, see your user name, and read what every user can, such as `/Applications`.
- GitHub's runner starts and reaches GitHub, but I have not run a GitHub job in it.
- Signing needs macOS's keychain service. I have not checked whether a job can use it to lock your keychain, which would make macOS ask for your password.

### A macOS user for jobs

A second layer is possible: a hidden macOS user that owns the jobs. Your files stay closed even if the sandbox fails, Xcode's temporary folders are no longer shared, and "end everything of this user" uses no undocumented call. It needs your administrator password once, and permission for Stoker to start programs as that user. I have not tried it. I recommend it as a step of its own, after the first version works.

**macOS (VM) waits.** Apple's framework cannot start the installed macOS in isolation, so a macOS machine needs its own copy, a 20 GB download. Apple also allows only two at once; a third refused to start here. It fits behind `Sandbox` when you want it.

## How a job asks for macOS

| Label or tag | Runs in |
| --- | --- |
| `stoker` | Linux, as today |
| `stoker-macos` | macOS |

A workflow says only that it needs macOS. Whether that means Local or VM is a setting of the project in Stoker, so the workflow does not change when you switch.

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
6. Add GitLab with macOS (Local), starting with deleting runners. This is the first use: a GitLab job that builds and signs a macOS app.
7. Add GitLab with Linux machines.
8. Add macOS (Local) for GitHub.
9. Add the macOS user for jobs, if the owner wants it.

## Decisions

| Question | Answer |
| --- | --- |
| The shapes and the names | Agreed |
| macOS (Local) | Off for each project until its owner switches it on, never for public repositories, and as closed as possible |
| What comes first | GitLab with macOS (Local) |
| Conventional Commits | Yes, from step 1 |
| The labels `stoker` and `stoker-macos` | Open |
| A macOS user for jobs, as step 9 | Open |
