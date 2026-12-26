# Stoker

Keeps your GitHub Actions runners fed.

Stoker is a small macOS app that runs GitHub Actions jobs on your own Mac. Each job gets a fresh Linux machine with Docker, which is deleted when the job ends. More machines start when jobs wait, up to a limit you choose.

![The Stoker window with two busy runners, one waiting job and the last results](docs/window.png)

It needs an Apple silicon Mac with macOS 14 or later. It does not need Docker Desktop, OrbStack or any other app: the machines run on Apple's Virtualization framework.

## Set up

1. Run `./scripts/install.sh`, then open Stoker from Applications. Building needs [Blood](https://github.com/anomalyco/blood) 0.0.23 and Xcode's command line tools.
2. Stoker opens at its setup steps. Choose **Create token on GitHub**. The page opens with the two permissions filled in: Actions to read, Administration to write. Pick the repositories, create the token and copy it.
3. Choose **Paste token**, then pick a repository. Its first image takes about three minutes, because Ubuntu is downloaded once.
4. Send a job to your Mac in the workflow. The last step lists your workflow files and shows the job when it arrives:

```yaml
runs-on: stoker
```

Only use it for private repositories. In a public one, anybody who opens a pull request can run code on your Mac's runners.

## Setup scripts

Every machine has Ubuntu 24.04, Docker with Compose and Buildx, Git, Python and C build tools. If a repository's jobs need more, open the repository in the sidebar and choose **Write script**. The script runs once as root while the image is prepared, and saving it prepares a new image. The machines are ARM64, so download ARM64 packages.

## What to expect

- A new machine is ready in about 5 seconds. One is kept ready, so most jobs start at once.
- An idle machine uses about 1.3 GB of the Mac's memory. A busy one uses up to its limit.
- No new machine starts on battery, when it would leave less than 4 GB of memory for everything else, or with less than 8 GB of free disk space.
- The Mac stays awake while a job runs, unless you close the lid.
- Closing the window changes nothing. A helper runs in the background and starts at login.

## Where things are kept

The token is in your Keychain, and never in a file or a process list. Everything else is in `~/Library/Application Support/Stoker`: the database with settings and finished jobs, setup scripts, logs and disks.

Machines reach the internet, but not your Mac or your local network. The firewall for that is inside the machine, so it stops accidents rather than an attacker: a job can use `sudo`.

To remove Stoker, choose **Remove** beside the token in Settings, then run:

```sh
launchctl bootout gui/$(id -u)/local.stoker.helper
rm ~/Library/LaunchAgents/local.stoker.helper.plist
rm -r ~/Library/Application\ Support/Stoker /Applications/Stoker.app
```

## Work on it

| Command | What it does |
| --- | --- |
| `./scripts/dev.sh` | Builds a signed development copy at `.build/stoker`. |
| `./scripts/check.sh` | Runs every check that CI runs: the compiler, tests, lint, a release build, and a real update from one signed app to the next. |
| `blood test` | Runs only the quick tests. |
| `.build/stoker picture out.png` | Draws the window with sample data. The list of pages and options is at the top of `app/pictures.blood`. |
| `bun tests/github.ts` | Starts a fake GitHub on port 4777. Queue jobs with `curl 'localhost:4777/queue?names=a,b'`. |

To try the helper against the fake GitHub, give it a folder of its own and copy `tests/runner.sh` to `setup/test-demo.sh` in it:

```sh
export STOKER_HOME=/tmp/stoker STOKER_API=http://localhost:4777 STOKER_TOKEN=good
mkdir -p $STOKER_HOME/setup && cp tests/runner.sh $STOKER_HOME/setup/test-demo.sh
.build/stoker helper &
sqlite3 $STOKER_HOME/stoker.db "insert into repositories values ('test/demo', 0, 1, 2, 4)"
```

## Release

Run the **Release** workflow on GitHub and pick `patch`, `minor` or `major`, or run `./scripts/release.sh minor` on a Mac where `gh` is signed in. Both check `main`, build and sign the app, commit the new version and publish it. Every copy of Stoker offers it within an hour.

The workflow needs two secrets: `SIGNING_CERTIFICATE`, the certificate and its key exported from Keychain Access as a `.p12` file and encoded with `base64 -i`, and `SIGNING_PASSWORD`, the password you gave that file. Always sign with a certificate of the same Apple team, because Stoker refuses an update from any other.

[ARCHITECTURE.md](ARCHITECTURE.md) says how the code is divided and how its processes talk.
