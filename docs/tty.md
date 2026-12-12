<!--
SPDX-FileCopyrightText: 2026 Jei Blanchard <jjb@eng.ufl.edu>

SPDX-License-Identifier: ISC
-->

# Terminal Mode (tty.sh)

_Full tree only._ `tui.sh`'s device layer and `raw.sh`'s line-tier raw input
share the terminal-mode primitives and the raw-input probes here. The
line-based tree does not ship this module, so `compat.sh` carries no `stty`
code and the line layer never asks for it.

Source it after `compat.sh`, or let `tuish_need` pull it:

```sh
_tuish_src_dir=./src
. "$_tuish_src_dir/compat.sh"
tuish_need tty   # tui and raw do this themselves
```

## API

| Call | Effect |
|---|---|
| `_tuish_tty_save` | Snapshot `stty -g` into `_tuish_tty_saved`; callers copy it into their own state |
| `_tuish_tty_raw` | Enter raw mode: one `stty` call every build accepts, plus a best-effort `discard undef` |
| `_tuish_tty_restore [SNAPSHOT]` | Restore `SNAPSHOT`, else the last saved state, else `stty sane echo icanon` |

These do not trap signals and do not touch screen state; the caller owns
that. Two modules can therefore both enter and restore raw mode without
clobbering each other, as long as each keeps its own snapshot.

## Probes

Set once at load, `1` or `0`, and never re-probed:

| Flag | Meaning |
|---|---|
| `_tuish_stty` | `stty` can set raw mode on the current stdin (save/raw/restore probe, not a PATH check) |
| `_tuish_read_n` | `read -n 1` reads one key |
| `_tuish_read_k` | `read -k 1` reads one key (zsh) |
| `_tuish_read_s` | `read -s` is supported |
| `_tuish_read_t` | `read -t` is supported |
| `_tuish_read_dd` | `dd` can read a byte (the last-resort single-key backend) |

Each probe verifies behavior, not recognition: zsh accepts `read -n` as a
completion flag that reads nothing, so a parse-only check would lie. Like
`compat.sh`'s probes they run in command substitutions, so a fork-free shell
can load them; `stty` is probed by actually saving, setting and restoring the
terminal state, because a fork-free host can ship the applet and still reject
the ioctl.

### The `dd` tier

`dd` is not part of the minimal core (see the architecture spec), but on a
shell that has `stty` and no `read -n`/`-k` — dash — it is the only way to get
single keys. When the probe finds it, `raw.sh` uses `_tuish_dd_byte`: one
`dd bs=64 count=1` fills a buffer (with a sentinel that preserves trailing
newlines), then bytes are popped one at a time under the byte guard. Read
timing is `min 0 time 1`, so a key returns immediately and an empty read is a
0.1 s idle tick. Expect ~4 ms per key burst and a 10 Hz idle floor; NUL bytes
cannot be represented in a shell variable. Without `dd` the tier stays `line`,
unchanged.

## Notes

- busybox validates the whole `stty` argument list before applying it; one
  flag it lacks would abort the entire call and leave the terminal cooked.
  `_tuish_tty_raw` therefore uses a portable set and a separate best-effort
  call.
- `tty.sh` appends the full-screen entry points to `_tuish_fnfix_skip` before
  any `tuish_fnfix` call, so the ksh93 `local` fixup leaves them alone. The
  list is matched as `*" $name "*`, so the appended value ends with a space;
  without it the last name is converted instead of skipped.
