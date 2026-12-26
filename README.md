<div align="center">
  <img src="assets/icon/icon.svg" width="128" alt="A furnace with a fire behind its bars">
  <h1>Stoker</h1>
  <p>Keeps your GitHub Actions runners fed.</p>
</div>

Stoker is a small macOS app that runs GitHub Actions jobs on your own Mac. Every job gets a fresh Linux machine with Docker, and the machine is deleted when the job ends. More machines start when jobs wait, up to a limit you choose.

![The Stoker window with two busy runners, one waiting job and the last results](docs/window.png)

You need an Apple silicon Mac with macOS 14 or later, and nothing else. The machines run on Apple's Virtualization framework, so there is no Docker Desktop to install.

> [!WARNING]
> Only use Stoker for private repositories. In a public one, anybody who opens a pull request can run code on your Mac's runners.

## Install

```sh
curl -fsSL -o /tmp/Stoker.zip https://github.com/armandkrynauw/stoker/releases/latest/download/Stoker.zip
ditto -x -k /tmp/Stoker.zip /Applications
open /Applications/Stoker.app
```

Stoker then offers new versions by itself. To build it from source instead, see [CONTRIBUTING.md](CONTRIBUTING.md).

## Set up

The window takes you through these steps:

1. Choose **Create token on GitHub**. Pick your repositories, create the token and copy it. The permissions are already filled in.
2. Choose **Paste token**, then pick a repository. Preparing its first image takes about three minutes.
3. Send a job to your Mac by changing one line in the workflow:

```yaml
runs-on: stoker
```

## What your jobs get

Ubuntu 24.04 on ARM64, with Docker, Compose, Buildx, Git, Python and C build tools. If they need more, open the repository and choose **Write script**. The script runs once, as root, while the image is prepared.

## How it treats your Mac

- No machine runs while no job waits. A waiting job starts its own, which takes a few seconds. To save those, raise **Kept ready** for a repository. Each ready machine takes about 0.4 GB of memory.
- A busy machine takes at most 2 GB, unless you allow it more. A job that needs more gets slower instead of failing. The Mac gets the memory back when the job ends.
- New jobs wait while the Mac is on battery, or low on memory or disk space.
- The Mac stays awake while a job runs, unless you close the lid.
- A helper runs in the background and starts at login, so you can close the window.
- Your token stays in the Keychain. Everything else is in `~/Library/Application Support/Stoker`.
- Machines reach the internet, but not your Mac or your local network. That firewall is inside the machine, and a job can use `sudo`, so it stops accidents and not an attacker.

## Remove

Choose **Remove** beside the token in Settings, then run:

```sh
launchctl bootout gui/$(id -u)/local.stoker.helper
rm ~/Library/LaunchAgents/local.stoker.helper.plist
rm -r ~/Library/Application\ Support/Stoker /Applications/Stoker.app
```
