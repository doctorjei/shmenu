<!--
SPDX-FileCopyrightText: 2026 Alexandre Gomes Gaigalas <alganet@gmail.com>

SPDX-License-Identifier: ISC
-->

# Shell Compatibility

## Supported Shells

| Shell      | Version  |
|------------|----------|
| dash       | 0.5+     |
| bash       | 4+       |
| zsh        | 5+       |
| ksh93      | AJM 93u+ |
| mksh       | R59+     |
| busybox sh | 1.30+    |

dash is the development floor; the line-layer suites run green on all six. No
shell feature is used without a probe or a POSIX slow sibling (see
`compat.sh` and `str.sh`).

## Locale

The byte-oriented work (display width, UTF-8 decoding, byte-level slicing)
runs under `LC_ALL=C`/`LC_CTYPE=C`, but only for the duration of the calls
that need it: a re-entrant guard pins it and restores the caller's locale on
return. compat.sh restores the host's locale at the end of loading, so
external commands an app runs afterwards see the user's real locale, and
`tuish_str_width` is correct whatever that locale is. See
[compat.md](compat.md#host-state).

The original values are kept in `_tuish_orig_lang`, `_tuish_orig_lc_all`, and
`_tuish_orig_lc_ctype` (with `_tuish_orig_lc_all_set` /
`_tuish_orig_lc_ctype_set` distinguishing unset from empty).

The box glyph rows are literal UTF-8; nothing in the line layer needs the
locale to decide what to draw.

## Module Sourcing Order

`compat.sh` must be sourced first (shell normalization and the loader). After
that, with the module path set (`_tuish_src_dir`, plus `_tuish_mod_path` for a
second root), `tuish_need` pulls dependencies in the order each module declares
them. With both unset (manual mode), source in an order that satisfies these
requirements:

- `str.sh` requires `ord.sh`
- `box.sh` requires `ord.sh` and `str.sh`
- `prompt.sh` requires `palette.sh`
- `form.sh` requires `box.sh`, `prompt.sh`, and `palette.sh`
- `progress.sh` requires `str.sh`

`palette.sh` is standalone: it emits its own SGR and needs no other module.
No line-layer module touches a tty, sets stty, moves the cursor, or enters raw
mode. Prompts read one line from stdin; on bash with a terminal and the palette
on, `prompt.sh` selects the readline backend (`read -e` plus `bind`), which adds
arrows, history, TAB-fill of a choice's default, and path completion. That probe
is `_tuish_readline` in `compat.sh`.

Entry scripts that do not run from the source directory set `_tuish_src_dir` to
the directory containing the modules and source through it:

```sh
_dir="$(cd "$(dirname "$0")" && pwd)"
_tuish_src_dir="${_dir}/../src"
. "${_tuish_src_dir}/compat.sh"
```

With that set, `tuish_need MODULE...` resolves dependencies: it checks the
target's load guard first and sources only what is missing, looking in
`_tuish_src_dir` and then in the colon-separated `_tuish_mod_path` directories.
The first match wins; a later copy of the same name is reported as shadowed and
ignored. With both variables unset, `tuish_need` is in manual mode — it skips
unloaded modules, so the caller's source order remains the contract.

## Shell-Specific Notes

### bash
Full support. The readline prompt backend is available here only.

### zsh
Full support. compat.sh disables the zsh options that break POSIX behavior
(`FLOW_CONTROL`, `GLOB`, `NO_MATCH`, …) at source time.

### ksh93
Full support, but it costs one trick, and the trick is worth understanding.

`local` is aliased to `typeset` — and **`typeset` does not create a local
variable in a POSIX `f () { ... }` function.** It only does so in a ksh-style
`function f { ... }` one. Every function in this toolkit is POSIX-style, so on
ksh93 that alias is a lie: every `local` declares a *global*, and a framework
helper's scratch variable would overwrite a caller variable of the same name.

So an app calls `tuish_fnfix` (compat.sh) after every module is sourced: it
dumps each framework function with `typeset -f` and re-declares it with the
`function` keyword, which makes `local` mean local. Detection is by **feature**
— declare a local in a throwaway function and see whether it escapes — not by
shell name, so every other shell skips it.

The `tuish_str_*` readers are deliberately left POSIX: ksh-style functions are
**statically scoped**, so a callee cannot see a caller's local. The toolkit's
no-fork idiom passes a variable *name* (`tuish_str_width _t`) for the callee to
dereference. Left POSIX, they run in the caller's scope and can still read what
they were handed. `tests/unit/test_scope.sh` and `test_width.sh` pin this.

### mksh (MIRBSD KSH)
Full support. `local` is aliased to `typeset`. Uses `echo -ne` instead of
`printf` for output (mksh has no builtin `printf`); `compat.sh` handles the
difference and the line modules write through it.

### busybox sh
Works with limitations:
- String utilities use `${var:off:len}` where the build supports it and a
  byte-stripping slow sibling otherwise; both are tested.

## String Utilities

The `tuish_str_*` functions prefer `${var:off:len}` parameter expansion
(bash, zsh, ksh93, mksh) and fall back to a POSIX byte-stripping sibling when
the build lacks it. Width, slicing and padding are therefore available on all
six supported shells; only the cost differs.
