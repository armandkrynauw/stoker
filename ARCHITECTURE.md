# Architecture

Stoker is one program with four jobs, picked by its first argument in `app/main.blood`: the window, the background helper (`helper`), an image build (`image`) and one Linux machine (`machine`).

## Packages

Each package may only use the ones above it, and the compiler checks this.

| Package | What lives there |
| --- | --- |
| `core` | Rules and records: what the owner chose, what the helper saw, which runners to start, and how numbers read. It declares no capabilities, so it cannot reach files, the network or the clock, and every rule can be tested. |
| `engine` | Everything outside the program: GitHub, the Linux machines, images, the Keychain and macOS. The helper's loop is here too. |
| `app` | The window. `model.blood` holds what it knows and what each click does, `shell.blood` the frame, `pages/` one file for each page, and `parts/` the pieces that pages share. |

`tests/` holds the stand-in for GitHub, `scripts/` the build and install commands, and `assets/` the icon.

## How the processes talk

The window and the helper only share files in `~/Library/Application Support/Stoker`.

- The window writes `config.json` and one file in `orders/` for each request.
- The helper writes `state.json` every few seconds, and logs in `logs/`.
- The helper adds every finished job to `history.db`, a SQLite database, and the window reads it for the statistics. The last 50 jobs also keep their steps, load and log.
- An image build writes how far it is in `images/`.
- A machine is a folder in `machines/`. Its process holds a lock on the `held` file there for as long as it lives, so the helper can find it again after a restart.

## The life of a job

1. The helper asks GitHub which jobs wait for the `stoker` label.
2. `core.plan` answers which runners to start and which to let go.
3. The engine copies the repository's image, which takes no space until something is written, and starts a machine from the copy.
4. The machine registers with GitHub for one job. While it runs, the helper reads its CPU, memory and log.
5. When the runner ends, the machine is deleted.
