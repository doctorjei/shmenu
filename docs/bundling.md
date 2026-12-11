<!--
SPDX-FileCopyrightText: 2026 Jei Blanchard <jjb@eng.ufl.edu>

SPDX-License-Identifier: ISC
-->

# Bundling an App (scripts/bundle.sh)

`scripts/bundle.sh` emits a single file containing an app and every module it
needs, so the artifact runs on a machine with no `src/` tree beside it. Modules
are POSIX sh; the artifact keeps the app's shebang. Stdout is the product:

```sh
sh scripts/bundle.sh examples/line-demo.sh > line-demo.sh
sh line-demo.sh
```

Success is silent, except for a module name found in both module directories:
the first copy wins and the shadowed copy is reported on stderr (see
`--mod-dir`). Diagnostics go to stderr, and nothing reaches stdout unless the
whole artifact was composed and parsed under the interpreter its shebang names,
so a pipe never receives a truncated script.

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
The same is true of the `tuish_fnfix` call an app makes after its last
`tuish_need`: it is a statement, not loading, so it sits below the end marker.

## What gets inlined

- `compat` always comes first. The rest is the transitive closure of the app's
  declarations through each module's top-level `tuish_need` line, emitted in
  dependency order. Cycles and missing modules are errors.
- A `tuish_need` found in the app body is added to the closure too. Dynamic
  loading — `. "$_tuish_src_dir/$var.sh"`, or any other `_tuish_src_dir` use in
  the body — cannot be resolved at build time and is refused.
- Each module is wrapped in its own load guard, so sourcing a bundle into a
  host that already loaded those modules keeps the host's state.
- `_tuish_src_dir` and `_tuish_mod_path` are saved, emptied while the modules
  are inlined, and restored afterwards; the artifact never sources from disk
  itself.

The header above the markers is kept verbatim, shebang first, with a one-line
provenance stamp on line 2. The body below the end marker is kept verbatim
except for `#@embed` expansion (below).

## Options

| Option | Meaning |
|---|---|
| `--src DIR` | Toolkit module directory (default: `<repo>/src`). |
| `--mod-dir DIR` | The app's own module directory, looked up before `--src`. |
| `--list-embeds` | Print the resolved embedded file paths instead of the artifact; every check still runs. |
| `-h`, `--help` | Usage. |

### An app with its own modules

An app that lives outside the toolkit tree can keep its own modules beside its
sources. `--mod-dir` names that directory; a `tuish_need` name is looked up
there first, then in `--src`, and the two sets close together. The first match
wins. A name present in both is a shadowed name: the build still succeeds, and
the ignored copy is reported on stderr.

```sh
sh scripts/bundle.sh --mod-dir installer droste-setup.sh > droste-setup.bundle
```

At development time the same lookup is `tuish_need`'s runtime module path:
`_tuish_src_dir` is the app's own directory and `_tuish_mod_path` holds the
toolkit directory (see `docs/compat.md`). The app's loading region therefore
sets both before its first `tuish_need`, after sourcing `compat.sh` from the
toolkit:

```sh
#@bundle
_toolkit="${TUISH_SRC:-../shmenu/src}"
_tuish_src_dir="$_toolkit"
. "$_tuish_src_dir/compat.sh"
_tuish_src_dir="${_dir}/installer"
_tuish_mod_path="$_toolkit"
tuish_need ui form
#@bundle-end
```

The bundle discards those assignments like any other loading state; the modules
they name are what matters.

### Embedding a file

A line alone inside text bundle copies — a module or the app body — replaces
itself with a file's contents:

```sh
cat <<'PY'
#@embed py/pull_manifest.py
PY
```

The program stays a real `.py` file (lintable, testable) and ships embedded in
the artifact. The rules:

- The path is relative to the file containing the directive. If it is not found
  there, the `--mod-dir` root is tried.
- The previous line must open a **quoted** heredoc (`<<'DELIM'`); an unquoted
  heredoc would expand data at run time.
- The embedded file must contain no line equal to `DELIM` — it would truncate
  the heredoc.
- Each file may be embedded once per build.
- The header above the markers is kept verbatim and is not scanned; a directive
  there is refused rather than passed through.

`--list-embeds` prints the resolved paths (one per line) instead of the
artifact, after running every build check. That is the set the app-side checks
below compare against.

## Checking an app

`scripts/check-app.sh` builds the app and checks properties a successful build
does not prove on its own:

```sh
sh scripts/check-app.sh installer/app.sh --mod-dir installer \
   --embed-root installer/py
```

- the build writes nothing to stderr (a shadowed module is a finding);
- two builds are byte-identical;
- no `#@bundle` or `#@embed` directive survives in the artifact;
- every regular file under each `--embed-root DIR` is named by some `#@embed`
  (the reverse of bundle's own directive check).

It is silent on success; findings go to stderr and the exit status is 1. The
embed-root check is app policy — bundle cannot know which files are meant to
ship — so an app declares it, e.g. for its `py/` programs.

## Limits

- No compression inside the bundle itself. `scripts/pack.sh` (below) is the
  delivery-stage size reducer; its default delivery wraps the artifact in
  gzip/base64 (or an RPM that `rpm2cpio` can read), while `--embedded` keeps
  the strict minimal core's dependency set (no gzip, base64 or awk).
- App-local sources: a `.` line in the loading region that is not a module
  source is refused; app modules join the closure through `--mod-dir` and
  `tuish_need`, not through a bare `cat`-style concatenation. The body is
  copied verbatim, so an app-local source there is not inlined.
<!-- #@full-only -->
- A full-screen app's `if -z "${_tuish_tui_loaded:-}"` wrapper can sit inside
  the region, but flags set by its branches (for example `_ed_standalone`) must
  be re-set below `#@bundle-end`, because the region is discarded.
<!-- #@full-only-end -->

## Packing (`scripts/pack.sh`)

A bundle is a source artifact; `pack.sh` produces a delivery artifact. There is
one pipeline; the level picks the artifact:

```sh
sh scripts/pack.sh apps/installer.sh > installer.sh        # level 0, gzip+RPM
sh scripts/pack.sh --pack apps/installer.sh > installer.sh # level 1
sh scripts/pack.sh --pack=3 apps/installer.sh > installer.sh
sh scripts/pack.sh --singularity apps/installer.sh > installer.sh  # level 4
sh scripts/pack.sh --pristine apps/installer.sh > installer.sh     # level -1
sh scripts/pack.sh --pack=0 --embedded apps/installer.sh > installer.sh
sh scripts/pack.sh --embedded --ksh93 apps/installer.sh > installer.sh
```

`--ksh93` asks for an artifact whose here-documents are valid UTF-8, so a
static `ksh -n` cannot hang on it; it changes only non-ASCII payloads (see
below).

| level | behavior |
|---|---|
| -1 (`--pristine`, `--pack=-1`) | byte-for-byte copy; never compressed |
| 0 (no flag, `--pack=0`) | strip and rename only |
| 1 (`--pack`) | fast preset: custom packing search |
| 2 (`--pack=2`) | coarse k-grid search |
| 3 (`--pack=3`) | all-k search plus exact retrains |
| 4 (`--pack=4`, `--singularity`) | exact, both RLE branches — the reference |

Every level 0+ candidate is compared against level 0 (and higher levels pool
the lower levels' searches), so packing never makes a file bigger. Redundant
level aliases are allowed; conflicting levels are an error.

The stages:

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
3. **Custom pack** (levels 1+). Three stages share 23 inert ASCII control
   bytes: the highest-value **word tokens**, **line-local BPE** merges (byte
   pairs never spanning a newline or an escape byte), and **hybrid RLE**.
   RLE encodes ASCII space runs as `ESC_S count` (2 bytes) and repeated other
   character units as `ESC_U length count unit` (3 + character bytes), so
   repeated UTF-8 glyphs and wide spaces are caught too; the length byte keeps
   a token from bleeding into an adjacent identical byte. Units with a newline,
   an escape byte, or `&` `\` `/` are skipped. A literal escape byte in the
   payload is written `ESC !` and restored by a final pair of rules, so RLE is
   never disabled by one. A staged search ranks words→BPE against
   BPE→words on a stratified sample, then prepends RLE to the winner; level 4
   tries both RLE branches. Rule tables are emitted either as literal `sed`
   rules or as a smaller `printf`-generated runtime table; both are built and
   the cheaper one is kept for the chosen delivery.
4. **Delivery.** `--embedded` emits the raw artifact. The default wraps it in a
   constant 213-byte v4 RPM header plus `gzip -9` plus base64; the wrapper
   decodes with `base64 -d | tail -c +214 | gunzip`, and on UBI Minimal (no
   `gunzip`) pipes the same bytes to `rpm2cpio`. Level -1 is never compressed.

BPE merges are byte-level: a merge may cross a UTF-8 character, so the
encoded stream is not necessarily valid UTF-8. Shells are the only supported
consumers. Every shell is fine because the decoder forces `LC_ALL=C` while it
reads the rule and payload here-documents and never asks the shell to parse
the encoded bytes under a UTF-8 locale; the caller's locale is restored before
`eval`, so the payload behaves normally. The default-delivery wrapper passes
the caller's locale to the inner artifact and restores it at the same point.
The default delivery's outer file is pure ASCII, so `sh -n` / `ksh -n` on it
are safe. Execution and piped input are byte-identical on bash/zsh/ksh/mksh/
dash/busybox, including ksh under `C.UTF-8` and `en_US.UTF-8`. RLE units
remain whole characters; a byte-periodic RLE variant measured identical on
the test set, so the simpler form is kept.

An `--embedded` artifact can hold invalid UTF-8, and **ksh93 93u+m hangs**
when `-n` parses such a here-document under a UTF-8 locale: `-n` does not
execute the `LC_ALL=C` prologue. Piped input reproduces it, and a minimal
here-document holding one lone `0xE4` hangs even from a file. ksh93 is the
only shell affected; bash, dash, zsh, mksh and busybox parse the same bytes.
`--ksh93` restricts BPE merges to ASCII byte pairs, which keeps every high
byte part of a whole source character, so the artifact is valid UTF-8 whenever
the source is; an invalid-UTF-8 source is refused rather than claimed safe.
ASCII payloads pack to the same size; glyph-heavy payloads pay a small
premium (glyph-saturated probe +14.6%, `src/ord.sh` +1.5%).

The wrapper keeps the payload in a quoted here-document, so `cat packed.sh |
sh` works (a `$0` extractor cannot) and the artifact still parses. The rule
table is read through a shell function (`_shmenu_rules () { cat <<'…' }`)
rather than a here-document directly inside `$(...)`: bash 5.2 collapses two
adjacent `0x01` bytes in that position, and `0x01` is the first BPE token. It
defines the ksh `local` alias before the eval because an alias is parse-time
and the eval parses the payload before running it. The decode runs as
`LC_ALL=C sed`, as do the build-time awk/sed passes and the parse checks:
these are byte operations and must not depend on the caller's locale.

### Release builds

`scripts/release.sh --tag TAG [--flavors both|main|line-based] [--out DIR]`
archives `main` and generates the line-based package from it (not a branch)
as `shmenu-<flavor>-<tag>-<shortsha>.tar.gz`, plus `SHA256SUMS` and a
`RELEASE.md` note; the output is deterministic and holds tracked files only.
The generated tree is tested before it is archived. On GitHub, **Actions →
Release → Run workflow** takes a tag and the flavors, runs the unit suite,
builds the same archives and publishes them to a GitHub Release. The
`line-based` archive is the dependency-minimal tree droste vendors.

Measured on droste's `droste-setup.sh` (514,771 B): the default level-4
artifact is **77,679 B**; the embedded artifact is **145,419 B** (the one-flag
embedded form was 167,381 B). The packed installer's full `--dry-run`
transcript, HOME state, `--help`, and piped `bash -s -- --help` are all
identical to the original's. The line-layer line-demo (about 90 KB bundled
after the module-path change) packs to about 26 KB embedded or 13 KB in the
default delivery at levels 2 and 4. Its output is
byte-identical to the unbundled demo on bash and busybox sh at levels 1, 2 and
4, both deliveries (re-measured 2026-12-04; zsh, ksh, mksh and dash were not
installed in the box for that pass).

The build checks are the contract: the stripped and renamed payloads parse
under the interpreter the shebang names; every custom candidate is decoded
back and compared byte for byte against the renamed payload, for both rule
tables; the gzip/RPM round-trip is exact; the chosen artifact parses; success
is silent and stdout is the only output. `eval` adds an `eval:` prefix to the
shell's command-not-found diagnostics; valid programs behave identically.
