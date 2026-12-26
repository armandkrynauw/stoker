This is a Blood workspace of three packages: `core`, `engine` and `app`.
Run `blood guide` for syntax/laws, `blood guide std` for typed stdlib signatures, and `blood guide list` for all topics.
Run `blood check` and `blood test` after edits (both auto-sync disk).

Read `ARCHITECTURE.md` before you move code between packages. A rule that can be decided without files, GitHub or a clock belongs in `core`, with its test.

- Set `STOKER_HOME`, `STOKER_API` and `STOKER_TOKEN` when you try the helper, so that it leaves the real one alone. Never let a test read the real token.
- After a run, `pgrep -f Virtualization.VirtualMachine` must list nothing that you started.
- Draw the window with `.build/stoker picture` and look at it after you change it.
- `std.sys.Fs.try_lock_path` locks a neighbouring file. A machine's `held` file is locked itself, by `engine/native/machine.m`.
