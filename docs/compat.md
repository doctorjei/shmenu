<!--
SPDX-FileCopyrightText: 2026 Alexandre Gomes Gaigalas <alganet@gmail.com>

SPDX-License-Identifier: ISC
-->

# Shell Compatibility Layer (compat.sh)

Shell normalization, the portable output primitive, the module loader, and the
one-time capability probes. Source first, before any other module.

```sh
. ./src/compat.sh
```

## What It Does

- Saves the host's glob state, `-e`/`-u` options and locale; uses `set -euf`
  and `LC_ALL=C`/`LC_CTYPE=C` while it loads; then puts the host's state back
  with `tuish_host_restore` (see [Host state](#host-state))
- Disables zsh-specific options (`FLOW_CONTROL`, `GLOB`, etc.) for POSIX
  compatibility
- Provides the re-entrant byte/noglob guard (`_tuish_guard_enter` /
  `_tuish_guard_leave`) that keeps byte-oriented string work and glob-safe
  word splitting local to a call
- Detects whether `printf` is usable for output (`_tuish_printf` flag)
- Probes shell features once at source time and caches them as `_tuish_*`
  flags: `_tuish_readline`, `_tuish_pipefail`, `_tuish_substr`,
  `_tuish_subst`, `_tuish_test`, `_tuish_arith`. Modules read the flags
  instead of re-probing. The probes run in command substitutions, not
  `( … )` subshells, so a fork-free shell (wasi-sh) can source the toolkit;
  a failing probe is contained and only its flag becomes 0. `local` is not
  probed: `tuish_fnfix` already makes it scope, and no module consumes a flag.
- Provides `_tuish_out()` for output (uses `printf` or `echo -ne` depending on
  shell)
- Aliases `local` to `typeset` for ksh93 compatibility, and provides
  `tuish_fnfix()` to make it mean local (see [compatibility.md](compatibility.md#ksh93))
- Provides `tuish_need()` for dependency-driven module loading

<!-- #@full-only -->
The full tree's raw-input probes (`_tuish_stty`, `_tuish_read_n/_k/_s/_t`,
`_tuish_read_dd`) live in `tty.sh`, not here; the same guard covers its raw
byte reads, md/hl lexing and base64.
<!-- #@full-only-end -->

The line layer never touches a tty: there are no terminal-mode primitives here
and no stty probe.

## Host State

Sourcing `compat.sh` does not leave the caller's **glob state, locale, or
`-e`/`-u`** changed. Before touching anything it saves `$-`'s `f`, `e` and `u`
bits and the value and set-ness of `LC_ALL`/`LC_CTYPE`; `tuish_host_restore`
(called at the end of the file, and available to an app) puts them back.

(On zsh, compat also normalizes zsh-specific options for POSIX compatibility.
Those zsh-only options are not restored; the `f` glob bit is, so globbing
returns to the host's setting.)

Functions that need byte-oriented strings or glob-safe word splitting do not
rely on a load-time pin. They call `_tuish_guard_enter` and a matching
`_tuish_guard_leave`: the **outermost** enter saves the caller's locale and
glob bit and pins `LC_ALL=C`/`set -f`; nested calls only count depth; the
outermost leave restores. So after loading, and after **any** shmenu call
returns, the host's glob state and locale are exactly what they were.

<!-- #@full-only -->
This covers the full-screen stack too: `read -n1` counts characters under a
UTF-8 locale, so the raw byte readers pin C for the read itself and restore
afterwards. Your event callbacks therefore run with the host's locale, not `C`.
<!-- #@full-only-end -->

What that buys an app:

- The host's glob loops keep matching files (shmenu no longer leaves noglob on).
- External commands the host runs see the host's locale, not `C`.
- Children no longer inherit `LC_ALL=C`.
- The host's `-e`/`-u` are untouched; an app that wants strictness sets
  `set -eu` itself.

A variable the host had unset is unset again, not emptied (`LC_ALL=` and no
`LC_ALL` are different to a shell). `LANG` is never modified. One caveat: a
locale variable the host had set but *not exported* is restored by value and
exported — shells have no portable way to un-export.

## Module Loading

`tuish_need MODULE...` ensures each named module is loaded, in the order given.
A module calls it at the top, after its own guard, to pull what its functions
need; an entry script can call it too:

```sh
_tuish_src_dir=./src
. "$_tuish_src_dir/compat.sh"
tuish_need form
```

- **Guard-first:** an already-loaded module (`_tuish_<name>_loaded`) is left
  alone, so repeated pulls are cheap and manual sourcing stays valid.
- **Module path:** a missing module is looked up in `_tuish_src_dir` first,
  then in the colon-separated directories of `_tuish_mod_path`. The first
  match wins; a later copy of the same name is reported as shadowed and
  ignored.
- **Either variable set:** auto-pull is requested; a name found in neither
  location is a loud error naming the searched roots.
- **Both unset:** manual mode. Unloaded modules are skipped and the caller's
  source order is the contract. This keeps old scripts working unchanged.
- `MODULE` is a file stem (`[A-Za-z0-9_]`), not a path. `compat.sh` is never
  pulled this way — it defines `tuish_need` and must be sourced first.
<!-- #@full-only -->
- `raw.sh` is not pulled incidentally; a module that is itself raw-input
  functionality may name it explicitly in its own `tuish_need`.
<!-- #@full-only-end -->

An app that keeps its own modules outside the toolkit tree points
`_tuish_src_dir` at them and `_tuish_mod_path` at the toolkit:

```sh
_tuish_src_dir="$TUISH_SRC"
. "$_tuish_src_dir/compat.sh"
_tuish_src_dir="$HERE/installer"
_tuish_mod_path="$TUISH_SRC"
tuish_need ui form
```

## Locale Handling

The toolkit measures display width and decodes UTF-8 from raw bytes; that work
must run in a byte-oriented locale. It is pinned per call by the guard, not
left on the host (see [Host state](#host-state)), so `tuish_str_width` is
correct whatever locale the host uses.

<!-- #@full-only -->
On the full tree the same guard covers raw input reads, md/hl lexing and
base64. `draw.sh` reads the recorded locale values to decide whether to use
Unicode box-drawing characters.
<!-- #@full-only-end -->

compat.sh still records what the host had when it was sourced:

| Variable                    | Description                                |
|-----------------------------|--------------------------------------------|
| `_tuish_orig_lang`          | Original `LANG` value                      |
| `_tuish_orig_lc_all`        | Original `LC_ALL` value (empty if unset)   |
| `_tuish_orig_lc_all_set`    | `set` if the host had `LC_ALL` set         |
| `_tuish_orig_lc_ctype`      | Original `LC_CTYPE` value (empty if unset) |
| `_tuish_orig_lc_ctype_set`  | `set` if the host had `LC_CTYPE` set       |

## Internal API

| Symbol            | Description                                                  |
|-------------------|--------------------------------------------------------------|
| `tuish_need()`    | Load modules on demand; guard-first, first match on `_tuish_src_dir` then `_tuish_mod_path`; manual mode when both are unset |
| `tuish_fnfix()`   | Re-declare framework functions as ksh-style so `local` scopes  |
| `tuish_host_restore()` | Restore the glob state, locale and `-e`/`-u` saved at load |
| `_tuish_guard_enter()` / `_tuish_guard_leave()` | Re-entrant byte/noglob guard: outermost enter pins `LC_ALL=C` + `set -f`, outermost leave restores |
| `_tuish_printf`   | `1` if `printf` is usable for output, `0` for mksh            |
| `_tuish_out()`    | Output primitive (printf or echo -ne depending on shell)      |
| `_tuish_readline` | `1` if bash's `read -e` plus `bind` is available (prompt backend) |
| `_tuish_substr`   | `1` if `${var:off:len}` works (str.sh fast paths)             |
| `_tuish_subst`    | `1` if `${var//pat/repl}` works                               |
