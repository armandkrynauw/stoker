<div align="center">
  <p><img src="assets/icon/icon.svg" width="128" alt="A furnace with a fire behind its bars"><br><b>Stoker</b><br>Burn your Mac, not your CI credits.</p>
  <h1></h1>
</div>

Stoker is a small macOS app that runs GitHub Actions jobs on your own Mac. Every job gets a fresh Linux machine with Docker, and the machine is deleted when the job ends. More machines start when jobs wait, up to a limit you choose. It needs an Apple silicon Mac with macOS 15 or later.

![The Stoker window with two busy runners, one waiting job and the last results](docs/window.png)

> [!WARNING]
> Only use Stoker for private repositories. In a public one, anybody who opens a pull request can run code on your Mac's runners.

## Install

```sh
curl -fsSL -o /tmp/Stoker.zip https://github.com/armandkrynauw/stoker/releases/latest/download/Stoker.zip
ditto -x -k /tmp/Stoker.zip /Applications
open /Applications/Stoker.app
```

Updates show up in the app. To build from source, see [CONTRIBUTING.md](CONTRIBUTING.md).

## Set up

The window takes you through these steps:

1. Choose **Create token on GitHub**. Pick your repositories, create the token and copy it. The permissions are already filled in.
2. Choose **Paste token**, then pick a repository. Preparing its first image takes about three minutes.
3. Send a job to your Mac by changing one line in the workflow:

```yaml
runs-on: stoker
```

## What your jobs get

Ubuntu 24.04 on ARM64, with Docker, Compose, Buildx, Git, Git LFS, the GitHub CLI, Node, Python, CMake and C build tools. Setup actions such as `actions/setup-node` and `ruby/setup-ruby` work as they do on GitHub's runners. If your jobs need more, open the repository and choose **Write script**. The script runs once, as root, while the image is prepared.

## Good to know

- **Menu bar.** The furnace burns while jobs run and shows how many. Yellow means that new jobs wait, red that something is wrong. Click it for CPU, memory and the jobs. You can close the window, and turn the furnace off in Settings.
- **Memory.** None while idle, and up to 2 GB for each running job. You can change the limit.
- **Start time.** A job waits a few seconds for its machine. Set **Kept ready** to skip the wait.
- **Downloads.** Packages from Bun, npm, pnpm, Yarn, pip, uv, Cargo, Go, Gradle, Maven and NuGet are kept for the next job, with no change to your workflow. Only a passed job on the default branch can change what is kept.
- **x86-64.** Programs and containers made for x86-64 run too if Rosetta is installed on your Mac. To install it, run `softwareupdate --install-rosetta`.
- **Battery.** Jobs wait until you plug in, unless you allow them.
- **Sleep.** The Mac stays awake during jobs, unless you close the lid.
- **Terminal.** Open a running job and choose **Open terminal** to look around its machine. It closes when the job ends.
- **Token.** It stays in your Keychain.
- **Network.** Jobs reach the internet over IPv4, but not your Mac or local network. A job with `sudo` can undo that, so only run code you trust.

## Uninstall

Choose **Remove** beside the token in Settings, then run:

```sh
launchctl bootout gui/$(id -u)/local.stoker.helper
rm ~/Library/LaunchAgents/local.stoker.helper.plist
rm -r ~/Library/Application\ Support/Stoker /Applications/Stoker.app
```
