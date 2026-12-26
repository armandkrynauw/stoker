This is a Blood package (`package.blood` + `.blood` files).
Run `blood guide` for syntax/laws, `blood guide std` for typed stdlib signatures, and `blood guide list` for all topics.
Run `blood check` and `blood test` after edits (both auto-sync disk).

Stoker is a macOS app; `README.md` says what it does and lists the commands. One program does every job, picked by its first argument in `main.blood`: the window, the background helper, an image build, and one Linux machine.

- The window and the helper only share files in `~/Library/Application Support/Stoker`: the window writes `config.json` and `orders/`, the helper writes `state.json`.
- Set `STOKER_HOME`, `STOKER_API` and `STOKER_TOKEN` when you try the helper, so that it leaves the real one alone. Never let a test read the real token.
- After a run, `pgrep -f Virtualization.VirtualMachine` must list nothing that Stoker started.
- Draw the window with `.build/stoker picture` and look at it after you change it.
- `std.sys.Fs.try_lock_path` locks a neighbouring file. A machine's `held` file is locked itself, by `native/machine.m`.
