<div align="center">
  <p><img src="assets/icon/icon.svg" width="128" alt="A furnace with a fire behind its bars"><br><b>Stoker</b><br>Burn your Mac, not your CI credits.</p>
  <h1></h1>
</div>

Stoker is a small macOS app that runs GitHub Actions and GitLab CI jobs on your own Mac. Every job gets a fresh place to run, Linux with Docker or macOS with Xcode, and it is deleted when the job ends. More machines start when jobs wait, up to a limit you choose. It needs an Apple silicon Mac with macOS 15 or later.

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

## Use GitLab

GitLab jobs run on [macOS](#macos), for example to build and sign a Mac app. Linux jobs from GitLab don't work yet.

1. In **Settings**, choose **GitLab** and add your server, or gitlab.com. Create the token there and paste it. The token's owner needs the role Maintainer in the project.
2. Add a project. Its jobs run in the [macOS sandbox](#macos), unless you choose something else on its page.
3. Send a job to your Mac in `.gitlab-ci.yml`:

```yaml
build:
  tags: [stoker-macos]
```

A server on your local network works too. Jobs can reach that server, but nothing else there.

## What your jobs get

Ubuntu 24.04 on ARM64, with Docker, Compose, Buildx, Git, Git LFS, the GitHub CLI, Node, Python, CMake and C build tools. Setup actions such as `actions/setup-node` and `ruby/setup-ruby` work as they do on GitHub's runners. If your jobs need more, open the repository and choose **Write script**. The script runs once, as root, while the image is prepared.

### macOS

Jobs can run on macOS too, for example to build and sign a Mac app. Use the other label in the workflow:

```yaml
runs-on: stoker-macos
```

They run in a sandbox on your Mac, unless you choose something else on the repository's page. In a public repository they are off until you choose, because anybody can open a pull request there. There are two places to choose from:

| | Sandbox | Virtual machine |
| --- | --- | --- |
| Disk space | None between jobs | About 30 GB, and 60 GB free to prepare it |
| First use | At once | About half an hour. Stoker downloads 20 GB from Apple |
| Runs in | Your own macOS, closed off with Apple's sandbox | A macOS of its own |
| Tools | Those on your Mac | The same Xcode as your Mac, Homebrew, and what your script installs |
| At a time | As many as your limit | Two, which is Apple's limit |
| `sudo` | No | Yes |

Both can sign apps and make disk images, and downloads aren't kept for the next job yet.

**Sandbox.** A job can't read your files or open your keychains, and nothing of it stays behind. It still shares macOS with you, so choose it only for code you trust. These don't work there: `notarytool`, simulators, and `hdiutil attach`, which `create-dmg` needs. Use `hdiutil create -srcfolder` to make a disk image.

**Virtual machine.** Stoker says how much space it needs and what your Mac has free before it downloads anything. You can cancel the setup in **Settings**, **macOS**, which deletes what was downloaded. To install more in the image, choose **Write script** in **Settings**, **macOS**. Each machine gets at least 4 CPUs and 8 GB of memory.

## Good to know

- **Menu bar.** The furnace burns while jobs run and shows how many. Yellow means that new jobs wait, red that something is wrong. Click it for CPU, memory and the jobs. You can close the window, and turn the furnace off in Settings.
- **Memory.** None while idle, and up to 2 GB for each running job. You can change the limit.
- **Start time.** A job waits a few seconds for its machine. Set **Kept ready** to skip the wait.
- **Downloads.** Packages from Bun, npm, pnpm, Yarn, pip, uv, Cargo, Go, Gradle, Maven and NuGet are kept for the next job, with no change to your workflow. Only a passed job on the default branch can change what is kept.
- **x86-64.** Programs and containers made for x86-64 run too if Rosetta is installed on your Mac. To install it, run `softwareupdate --install-rosetta`.
- **Battery.** Jobs wait until you plug in, unless you allow them.
- **Sleep.** The Mac stays awake during jobs, unless you close the lid.
- **Terminal.** Open a running job and choose **Open terminal** to look around its machine. It closes when the job ends. The macOS sandbox has no terminal.
- **Token.** It stays in your Keychain.
- **Network.** Jobs reach the internet over IPv4, but not your Mac or local network. A Linux job with `sudo` can undo that, so only run code you trust. A macOS job can't, but it reaches the internet through a proxy, which a few programs don't use.

## Uninstall

Choose **Remove** beside the token in Settings, then run:

```sh
launchctl bootout gui/$(id -u)/local.stoker.helper
rm ~/Library/LaunchAgents/local.stoker.helper.plist
rm -r ~/Library/Application\ Support/Stoker /Applications/Stoker.app
```
