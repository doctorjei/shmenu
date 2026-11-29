<!--
SPDX-FileCopyrightText: 2026 Jei Blanchard <jjb@eng.ufl.edu>

SPDX-License-Identifier: ISC
-->

# Bundling an App (scripts/bundle.sh)

`scripts/bundle.sh` emits a single POSIX sh file containing an app and every
module it needs, so the artifact runs on a machine with no `src/` tree beside
it. Stdout is the product:

```sh
sh scripts/bundle.sh examples/line-demo.sh > line-demo.sh
sh line-demo.sh
```

Success is silent. Diagnostics go to stderr, and nothing reaches stdout unless
the whole artifact was composed and passed `sh -n`, so a pipe never receives a
truncated script.

## Marking the loading region

An app brackets its module loading with two lines, each alone:

```sh
#!/bin/sh
# header comments and SPDX, kept verbatim

#@bundle
_dir="$(cd "$(dirname "$0")" && pwd)"
_tuish_src_dir="${_dir}/../src"
. "$_tuish_src_dir/compat.sh"
tuish_need form
#@bundle-end

# the app body, kept verbatim
```

The region between the markers is **discarded** and replaced by the modules.
Allowed inside it, after leading whitespace:

- blank lines and comments
- variable assignments
- `if` / `then` / `else` / `elif` / `fi`
- `. "$_tuish_src_dir/NAME.sh"`
- `tuish_need NAME...`

Anything else is an error naming the line. That closed list is the point: a
form the bundler does not understand cannot silently vanish from the artifact.

Assignments the body still needs (a standalone flag, `_dir`) belong **below**
`#@bundle-end`. The region's assignments are loading state and are dropped.

## What gets inlined

- `compat` always comes first. The rest is the transitive closure of the app's
  declarations through each module's top-level `tuish_need` line, emitted in
  dependency order. Cycles and missing modules are errors.
- A `tuish_need` found in the app body is added to the closure too. Dynamic
  loading — `. "$_tuish_src_dir/$var.sh"`, or any other `_tuish_src_dir` use in
  the body — cannot be resolved at build time and is refused.
- Each module is wrapped in its own load guard, so sourcing a bundle into a
  host that already loaded those modules keeps the host's state.
- `_tuish_src_dir` is saved, emptied while the modules are inlined, and
  restored afterwards; the artifact never sources from disk itself.

The header above the markers is kept verbatim, shebang first, with a one-line
provenance stamp on line 2. The body below the end marker is untouched.

## Options

| Option | Meaning |
|---|---|
| `--src DIR` | Module directory to inline from (default: `<repo>/src`). |
| `-h`, `--help` | Usage. |

## Limits

- No compression inside the bundle itself. `scripts/pack.sh` (below) is the
  delivery-stage size reducer; `gzip` is not in the minimal core, so an artifact
  must not depend on it.
- App-local sources: a `.` line in the loading region that is not a module
  source is refused; the body is copied verbatim, so an app-local source there
  is not inlined.
- A full-screen app's `if -z "${_tuish_tui_loaded:-}"` wrapper can sit inside
  the region, but flags set by its branches (for example `_ed_standalone`) must
  be re-set below `#@bundle-end`, because the region is discarded.

## Packing (`scripts/pack.sh`)

A bundle is a source artifact; `pack.sh` produces a delivery artifact with one
flag, one pipeline:

```sh
sh scripts/pack.sh --pack apps/installer.sh > installer-packed.sh
sh scripts/pack.sh apps/installer.sh            # identity: left as is
```

`--pack` runs all stages, in the only order that works:

1. **Strip.** Full-line comments and blank lines are dropped unless they are
   inside a here-document body, a multi-line quoted string, or a line continued
   from the previous one.
2. **Rename.** Identifiers the script *defines* become short generated names.
   Only names that look internal are touched — those containing an underscore
   or ALL-CAPS constants. English-looking names are the ones that double as
   message text and `case` labels, so renaming them corrupts output; they stay.
   Here-document bodies are data and are copied verbatim; members of a
   `${!PREFIX@}` variable family are never renamed (the family is looked up by
   spelling, e.g. the `C_*` colour variables); shell words, environment names
   and the `TUISH_`/`DROSTE_`/`PALETTE_`/`XDG_` prefixes are kept.
3. **Encode.** The most valuable word tokens left after renaming become single
   inert ASCII control bytes (never 0x80+ — invalid UTF-8 can hang ksh93 under
   a UTF-8 locale), restored by `sed` in the wrapper before `eval`. The table
   is generated from this payload, never guessed.

The wrapper keeps the payload in a quoted here-document, so `cat packed.sh |
sh` works (a `$0` extractor cannot) and the artifact still parses. It defines
the ksh `local` alias before the eval because an alias is parse-time and the
eval parses the payload before running it. The decode runs as `LC_ALL=C sed`,
as do the build-time awk/sed passes and the parse checks: these are byte
operations and must not depend on the caller's locale.

Measured on droste's `droste-setup.sh` (514,771 B): **167,381 B (67.5% off)**
with 267 renames and 23 tokens; `gzip -9` is 181,551 B (64.7%). The packed
installer's full `--dry-run` transcript, HOME state, `--help`, and piped
`bash -s -- --help` are all identical to the original's, and a packed line-demo
is byte-identical on bash/zsh/ksh/mksh/dash/busybox.

The build checks are the contract: the stripped and renamed payloads parse
under the interpreter the shebang names; the dictionary round-trip is
byte-exact; the artifact parses; success is silent and stdout is the only
output.
