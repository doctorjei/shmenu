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
- App-local sources (a `.` line outside the module set) cannot be bundled and
  are refused rather than left dangling.
- A full-screen app's `if -z "${_tuish_tui_loaded:-}"` wrapper can sit inside
  the region, but flags set by its branches (for example `_ed_standalone`) must
  be re-set below `#@bundle-end`, because the region is discarded.

## Packing (`scripts/pack.sh`)

A bundle is a source artifact; `pack.sh` produces a delivery artifact. It is
not a compressor in the gzip sense — there is no Huffman coding and no
back-references, because `sed` cannot decode those. It is minification plus a
generated substitution table, decodable with `cat` and `sed` alone:

```sh
sh scripts/pack.sh apps/installer.sh > installer-packed.sh
```

1. **Strip** (the default). Full-line comments and blank lines are dropped
   unless they are inside a here-document body, a multi-line quoted string, or
   a line continued from the previous one. The output is a plain script — no
   wrapper, so parse-time aliases (such as compat.sh's ksh `local=typeset`)
   behave exactly as in the source.
2. **Match** (`NTOK_MAX=23`). The most valuable word tokens in the stripped
   payload (word characters only, so no `sed` escaping is needed) are replaced
   by single inert control bytes. The table is generated from the payload,
   never guessed. This needs a wrapper: the payload is kept in a quoted
   here-document, decoded with `sed -e "$_shmenu_sed"`, and eval'd. The wrapper
   defines the ksh `local` alias before the eval, because an alias is parse-time
   and the whole payload is parsed before it runs. Piped execution
   (`cat packed.sh | sh`) still works, and the artifact still parses.

Measured on droste's `droste-setup.sh` (514,771 B): strip 196,919 B (61.7%
off); strip+match 179,266 B (65.2% off); `gzip -9` 181,551 B (64.7%) — the
packed artifact is smaller than gzip's and needs no decompressor. Both modes'
full `--dry-run` transcripts are byte-identical to the original's, and both
work on all six target shells.

The build checks are the contract: the stripped payload parses under the
interpreter its shebang names; the dictionary round-trip is byte-exact; the
artifact parses; success is silent and stdout is the only output.
