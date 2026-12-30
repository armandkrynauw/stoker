# Work on Stoker

Stoker is written in [Blood](https://github.com/anomalyco/blood). [ARCHITECTURE.md](ARCHITECTURE.md) says how the code is divided and how its processes talk.

You need Xcode's command line tools. The updater's test also needs [Bun](https://bun.sh) and a certificate to sign with, and is skipped without the certificate.

```sh
./scripts/install-blood.sh   # installs the compiler version this repository uses
./scripts/install.sh         # builds Stoker and puts it in /Applications
```

| Command | What it does |
| --- | --- |
| `./scripts/check.sh` | Runs the compiler, tests and lint, as CI does on every pull request. With a certificate it also makes a release build and a real update from one signed app to the next. |
| `./scripts/dev.sh` | Builds a development copy at `.build/stoker`. |
| `blood test` | Runs only the quick tests. |
| `.build/stoker picture out.png` | Draws the window with sample data. The pages and options are listed at the top of `app/pictures.blood`. |
| `bun tests/github.ts` | Starts a fake GitHub on port 4777. Queue jobs with `curl 'localhost:4777/queue?names=a,b'`, and add `&label=stoker-macos` for macOS. |
| `bun tests/gitlab.ts` | Starts a fake GitLab on port 4778, which also hands jobs to GitLab's real runner. |

To try the helper against the fake GitHub, give it a folder of its own:

```sh
export STOKER_HOME=/tmp/stoker STOKER_API=http://localhost:4777 STOKER_TOKEN=good
mkdir -p $STOKER_HOME/setup && cp tests/runner.sh $STOKER_HOME/setup/test--demo.sh
.build/stoker helper & sleep 2
sqlite3 $STOKER_HOME/stoker.db "insert into projects values ('test/demo', 1, 0, 'test/demo', 0, 1, 2, 4, 0)"
```

> [!CAUTION]
> Try changes to the macOS sandbox only in a virtual machine with macOS. A mistake in its rules can lock your keychains or stop your programs.

CI runs on GitHub's own Macs. Never move it to a Stoker runner: this repository is public, so a pull request could run code on somebody's Mac.

## Release

Run the **Release** workflow and pick `patch`, `minor` or `major`, or run `./scripts/release.sh minor` on a Mac where `gh` is signed in. Both check `main`, build and sign the app, and publish it. The version lives only in the release's tag, so nothing is pushed to `main`. Every copy of Stoker offers it within an hour.

The workflow needs two secrets: `SIGNING_CERTIFICATE`, the certificate and its key exported from Keychain Access as a `.p12` file and encoded with `base64 -i`, and `SIGNING_PASSWORD`, the password of that file. Always sign with a certificate of the same Apple team, because Stoker refuses an update from any other.
