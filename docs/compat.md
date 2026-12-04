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

- Sets `set -euf` for strict error handling
- Disables zsh-specific options (`FLOW_CONTROL`, `GLOB`, etc.) for POSIX
  compatibility
- Sets `LC_ALL=C` and `LC_CTYPE=C` for consistent byte handling across all
  shells (saves the original locale values so an app can restore them)
- Detects whether `printf` is usable for output (`_tuish_printf` flag)
- Probes shell features once at source time and caches them as `_tuish_*`
  flags: `_tuish_readline`, `_tuish_local`, `_tuish_pipefail`,
  `_tuish_substr`, `_tuish_subst`, `_tuish_test`, `_tuish_arith`. Modules read
  the flags instead of re-probing.
- Provides `_tuish_out()` for output (uses `printf` or `echo -ne` depending on
  shell)
- Aliases `local` to `typeset` for ksh93 compatibility, and provides
  `tuish_fnfix()` to make it mean local (see [compatibility.md](compatibility.md#ksh93))
- Provides `tuish_need()` for dependency-driven module loading

The line layer never touches a tty: there are no terminal-mode primitives here
and no stty probe.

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

compat.sh saves the original locale values before overwriting them:

| Variable               | Description               |
|------------------------|---------------------------|
| `_tuish_orig_lang`     | Original `LANG` value     |
| `_tuish_orig_lc_all`   | Original `LC_ALL` value   |
| `_tuish_orig_lc_ctype` | Original `LC_CTYPE` value |

**Note:** because `LC_ALL=C` is set globally, any user code that runs in the
same process (e.g., external commands that depend on locale for output
formatting) sees the C locale, not the user's original. If a callback needs the
original locale, restore it for that command:

```sh
my_callback () {
    LC_ALL="${_tuish_orig_lc_all:-}" my_external_command
}
```

## Internal API

| Symbol            | Description                                                  |
|-------------------|--------------------------------------------------------------|
| `tuish_need()`    | Load modules on demand; guard-first, first match on `_tuish_src_dir` then `_tuish_mod_path`; manual mode when both are unset |
| `tuish_fnfix()`   | Re-declare framework functions as ksh-style so `local` scopes  |
| `_tuish_printf`   | `1` if `printf` is usable for output, `0` for mksh            |
| `_tuish_out()`    | Output primitive (printf or echo -ne depending on shell)      |
| `_tuish_readline` | `1` if bash's `read -e` plus `bind` is available (prompt backend) |
| `_tuish_substr`   | `1` if `${var:off:len}` works (str.sh fast paths)             |
| `_tuish_subst`    | `1` if `${var//pat/repl}` works                               |
