# Fyleon terminal - what it is and what it is not

Open: workspace app bar > terminal icon. Nothing runs until the screen is opened; closing it stops a running command.

## Level 1: built-in commands (phone and desktop, always)
Written in Dart, so they behave the same everywhere and stay INSIDE the project folder (`/` = the project root; `..` above it is refused; `/etc/...` means project/etc/...).
`help, pwd, cd, ls [-a -l], cat, head/tail [-n N], mkdir [-p], touch, cp [-r], mv, rm [-r], echo, grep [-i -n -r], find [-name], wc, tree [-L], sha256sum, info, history, clear, date`.
- `rm` never deletes for good: after a question the items go to the Fyleon Trash (restore for 30 days). The project folder itself is never removed.
- `cp` / `mv` ask before replacing an existing file.
- Files over 1 MB and binary files are not shown by `cat`.
- NOT supported (and the terminal says so instead of pretending): pipes `|`, redirects `>` `<`, `;`, `&&`, `$VARIABLES`, backticks, wildcards in file names (except `find -name`), job control, interactive programs (editors, `less`, `ssh`).

## Level 2: real system commands (optional, off by default)
Menu > "Real system commands" (asks first). Unknown commands then go to the shell of the device, in the current folder:
- Windows / macOS / Linux: your own programs (git, flutter, python, node ... if installed) with YOUR user rights.
- Android: Android's own small shell (`sh` + toybox). There is NO git, python, node or flutter on a phone this way. (Termux or a Linux userland are a possible later add-on, not built.)
- iOS: no shell.
`sys <command>` forces the real command even when a built-in has the same name. Dangerous commands (`rm -rf`, `sudo`, `git push --force`, `git reset --hard`, `git clean -f`, `dd of=`, `mkfs`, `shutdown`, `curl | sh`, `del /s`, `format c:` ...) always show a confirmation with the full command; a "No" runs nothing. A command stops after 2 minutes or with the Stop button.

## Honest limits
- Not a full terminal emulator: no colours, no cursor control, no interactive input to a running program.
- The real shell on desktop was not tested in the chat (only the built-ins and the confirmation logic are covered by tests).
- Optional runtimes (Python, Node ...) are not downloaded by Fyleon in this version.
