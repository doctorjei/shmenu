#!/bin/sh

# SPDX-FileCopyrightText: 2026 Jei Blanchard <jjb@eng.ufl.edu>
#
# SPDX-License-Identifier: ISC

# Unit tests for scripts/bundle.sh — the single-file bundler.
#
# The artifact is the subject, so these bundle the real line-layer demos, run
# BUNDLED and UNBUNDLED under the shell in the test matrix, and compare the
# bytes. The error paths matter as much as the happy one: the bundler's whole
# job is to fail loudly when it cannot account for a line.

set -euf

TESTS_DIR="$(cd "$(dirname "$0")/.." && pwd)"
. "$TESTS_DIR/lib/test_framework.sh"

BUNDLER="$TESTS_DIR/../scripts/bundle.sh"
EXAMPLES="$TESTS_DIR/../examples"
# run_tests.sh sets this; direct runs default to the platform sh.
SH_CMD="${TUISH_TEST_SHELL:-sh}"

TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT

printf 'Unit tests: single-file bundler (%s)\n' "$SH_CMD"

# Bundle $@ into $TMP/out; status in $st, diagnostics in $TMP/err.
_bundle ()
{
	$SH_CMD "$BUNDLER" "$@" > "$TMP/out" 2> "$TMP/err"
}
_status ()
{
	if _bundle "$@"
	then st=0
	else st=$?
	fi
}
_same ()
{
	if cmp -s "$1" "$2"
	then printf yes
	else printf no
	fi
}

# ─── line-demo: builds, keeps its header, runs identically ───────────────────

_status "$EXAMPLES/line-demo.sh"
assert_eq "$st" 0 "line-demo: bundles"
assert_eq "$(cat "$TMP/err")" "" "line-demo: silent on success"
test -s "$TMP/out" && out_state=nonempty || out_state=empty
assert_eq "$out_state" "nonempty" "line-demo: emits an artifact"
cp "$TMP/out" "$TMP/line.sh"

assert_eq "$(head -n 1 "$TMP/line.sh")" "#!/bin/sh" "line-demo: shebang first"
case "$(sed -n '2p' "$TMP/line.sh")" in
	*'bundled by scripts/bundle.sh'*) prov=yes ;;
	*) prov=no ;;
esac
assert_eq "$prov" "yes" "line-demo: provenance on line 2"
case "$(cat "$TMP/line.sh")" in
	*'#@bundle'*) markers=left ;;
	*) markers=gone ;;
esac
assert_eq "$markers" "gone" "line-demo: no bundle markers survive"
# No source of a FIXED module path survives. compat.sh's own tuish_need body
# sources "$1.sh" and must stay; it is guarded by the emptied _tuish_src_dir.
if grep -qE '^[[:space:]]*\.[[:space:]]+"?[$]\{?_tuish_src_dir\}?/[A-Za-z0-9_]+\.sh' "$TMP/line.sh"
then sourced=left
else sourced=gone
fi
assert_eq "$sourced" "gone" "line-demo: no module source lines survive"

if $SH_CMD -n "$TMP/line.sh" 2>/dev/null
then parses=yes
else parses=no
fi
assert_eq "$parses" "yes" "line-demo: artifact parses"

$SH_CMD "$EXAMPLES/line-demo.sh" > "$TMP/line-orig.out" 2>&1 || :
$SH_CMD "$TMP/line.sh" > "$TMP/line-bundled.out" 2>&1 || :
assert_eq "$(_same "$TMP/line-orig.out" "$TMP/line-bundled.out")" "yes" \
	"line-demo: bundled output is byte-identical"

# Each module appears once (its load variable is set once).
for _m in compat box palette str ord
do
	n=$(grep -c "^_tuish_${_m}_loaded=1" "$TMP/line.sh" || :)
	assert_eq "$n" 1 "line-demo: $_m included exactly once"
done

# ─── form-demo: the same, through the prompt layer ───────────────────────────

_status "$EXAMPLES/form-demo.sh"
assert_eq "$st" 0 "form-demo: bundles"
cp "$TMP/out" "$TMP/form.sh"

printf 'p\n' | $SH_CMD "$EXAMPLES/form-demo.sh" > "$TMP/form-orig.out" 2>&1 || :
printf 'p\n' | $SH_CMD "$TMP/form.sh" > "$TMP/form-bundled.out" 2>&1 || :
assert_eq "$(_same "$TMP/form-orig.out" "$TMP/form-bundled.out")" "yes" \
	"form-demo: bundled output is byte-identical"
n=$(grep -c '^_tuish_form_loaded=1' "$TMP/form.sh" || :)
assert_eq "$n" 1 "form-demo: form module included exactly once"

# ─── Closed-list failure paths: refuse, say why, emit nothing ────────────────

printf '#!/bin/sh\necho hi\n' > "$TMP/nomarker.sh"
_status "$TMP/nomarker.sh"
test "$st" -ne 0 && bad=yes || bad=no
assert_eq "$bad" "yes" "no marker: refused"
assert_eq "$(cat "$TMP/out")" "" "no marker: no partial artifact"
case "$(cat "$TMP/err")" in
	*"#@bundle"*) said=yes ;;
	*) said=no ;;
esac
assert_eq "$said" "yes" "no marker: names the missing marker"

printf '#!/bin/sh\n#@bundle\nfoo bar\n#@bundle-end\necho hi\n' > "$TMP/badstmt.sh"
_status "$TMP/badstmt.sh"
test "$st" -ne 0 && bad=yes || bad=no
assert_eq "$bad" "yes" "unknown statement: refused"
case "$(cat "$TMP/err")" in
	*'foo bar'*) said=yes ;;
	*) said=no ;;
esac
assert_eq "$said" "yes" "unknown statement: names the line"

printf '#!/bin/sh\n#@bundle\n. "$_tuish_src_dir/nope.sh"\n#@bundle-end\necho hi\n' > "$TMP/nomod.sh"
_status "$TMP/nomod.sh"
test "$st" -ne 0 && bad=yes || bad=no
assert_eq "$bad" "yes" "missing module: refused"

printf '#!/bin/sh\n#@bundle\n. "$_tuish_src_dir/box.sh"\n#@bundle-end\nx=$x\n' > "$TMP/dyn.sh"
printf '#!/bin/sh\n#@bundle\n. "$_tuish_src_dir/box.sh"\n#@bundle-end\n. "$_tuish_src_dir/$x.sh"\n' > "$TMP/dyn.sh"
_status "$TMP/dyn.sh"
test "$st" -ne 0 && bad=yes || bad=no
assert_eq "$bad" "yes" "dynamic source in body: refused"

# A cycle needs its own module tree plus a compat (every bundle needs one).
mkdir -p "$TMP/cyc"
printf 'if test -n "${_tuish_compat_loaded:-}"; then return 0; fi\n_tuish_compat_loaded=1\ntuish_need ()\n{\n\t:\n}\n' > "$TMP/cyc/compat.sh"
printf 'if test -n "${_tuish_a_loaded:-}"; then return 0; fi\n_tuish_a_loaded=1\ntuish_need b\n' > "$TMP/cyc/a.sh"
printf 'if test -n "${_tuish_b_loaded:-}"; then return 0; fi\n_tuish_b_loaded=1\ntuish_need a\n' > "$TMP/cyc/b.sh"
printf '#!/bin/sh\n#@bundle\n. "$_tuish_src_dir/a.sh"\n#@bundle-end\n:\n' > "$TMP/cyc/app.sh"
_status --src "$TMP/cyc" "$TMP/cyc/app.sh"
test "$st" -ne 0 && bad=yes || bad=no
assert_eq "$bad" "yes" "dependency cycle: refused"
case "$(cat "$TMP/err")" in
	*cycle*) said=yes ;;
	*) said=no ;;
esac
assert_eq "$said" "yes" "dependency cycle: says so"

# A body that loads another module pulls it into the closure.
printf '#!/bin/sh\n#@bundle\n. "$_tuish_src_dir/box.sh"\n#@bundle-end\ntuish_need palette\n' > "$TMP/bodyneed.sh"
_status "$TMP/bodyneed.sh"
assert_eq "$st" 0 "body tuish_need: accepted"
n=$(grep -c '^_tuish_palette_loaded=1' "$TMP/out" || :)
assert_eq "$n" 1 "body tuish_need: module is in the closure"

# ─── --mod-dir: the app's own modules, toolkit as the second root ────────────
SRC_ABS=$(cd "$TESTS_DIR/../src" && pwd)
APPMODS="$TMP/appmods"
mkdir -p "$APPMODS"
cat > "$APPMODS/appmod.sh" <<'EOF'
if test -n "${_tuish_appmod_loaded:-}"; then return 0; fi
_tuish_appmod_loaded=1
tuish_need palette
tuish_appmod () { printf 'appmod:%s' "${_tuish_palette_loaded:-0}"; }
EOF

cat > "$TMP/modapp.sh" <<EOF
#!/bin/sh
#@bundle
_toolkit='$SRC_ABS'
_tuish_src_dir=\$_toolkit
. "\$_tuish_src_dir/compat.sh"
_tuish_src_dir='$APPMODS'
_tuish_mod_path=\$_toolkit
tuish_need appmod
#@bundle-end
tuish_appmod
EOF

_status --mod-dir "$APPMODS" "$TMP/modapp.sh"
assert_eq "$st" 0 "mod-dir: app bundles"
assert_eq "$(cat "$TMP/err")" "" "mod-dir: silent without a shadow"
cp "$TMP/out" "$TMP/modapp-bundled.sh"
n=$(grep -c '^_tuish_appmod_loaded=1' "$TMP/modapp-bundled.sh" || :)
assert_eq "$n" 1 "mod-dir: app module included once"
n=$(grep -c '^_tuish_palette_loaded=1' "$TMP/modapp-bundled.sh" || :)
assert_eq "$n" 1 "mod-dir: toolkit dep included once"

$SH_CMD "$TMP/modapp.sh" > "$TMP/modapp-orig.out" 2>&1 || :
$SH_CMD "$TMP/modapp-bundled.sh" > "$TMP/modapp-bundled.out" 2>&1 || :
assert_eq "$(_same "$TMP/modapp-orig.out" "$TMP/modapp-bundled.out")" "yes" \
	"mod-dir: bundled output matches unbundled"

# A name in both roots: the app copy wins and the toolkit copy warns.
cp "$SRC_ABS/palette.sh" "$APPMODS/palette.sh"
printf '\n_tuish_palette_shadow_marker=app\n' >> "$APPMODS/palette.sh"
_status --mod-dir "$APPMODS" "$TMP/modapp.sh"
assert_eq "$st" 0 "mod-dir: shadowed name still bundles"
assert_contains "$(cat "$TMP/err")" 'shadowed' "mod-dir: shadow warns"
assert_contains "$(cat "$TMP/err")" "$APPMODS/palette.sh" \
	"mod-dir: warning names the winner"
assert_contains "$(cat "$TMP/err")" "$SRC_ABS/palette.sh" \
	"mod-dir: warning names the loser"
n=$(grep -c '^_tuish_palette_shadow_marker=app' "$TMP/out" || :)
assert_eq "$n" 1 "mod-dir: the first copy is the one emitted"

# A name found nowhere names both searched roots.
printf '#!/bin/sh\n#@bundle\ntuish_need nope\n#@bundle-end\n:\n' > "$TMP/nope.sh"
_status --mod-dir "$APPMODS" "$TMP/nope.sh"
test "$st" -ne 0 && bad=yes || bad=no
assert_eq "$bad" "yes" "mod-dir: missing module refused"
assert_contains "$(cat "$TMP/err")" "$APPMODS" \
	"mod-dir: missing names the app root"
assert_contains "$(cat "$TMP/err")" "$SRC_ABS" \
	"mod-dir: missing names the toolkit root"

_status --mod-dir "$TMP/no-such-dir" "$EXAMPLES/line-demo.sh"
test "$st" -ne 0 && bad=yes || bad=no
assert_eq "$bad" "yes" "mod-dir: a missing directory is refused"
assert_contains "$(cat "$TMP/err")" 'no module directory' \
	"mod-dir: the missing directory is named"

_status "$EXAMPLES/line-demo.sh" --mod-dir
test "$st" -ne 0 && bad=yes || bad=no
assert_eq "$bad" "yes" "mod-dir: a missing argument is refused"

# The host's module paths survive the inlined prologue.
printf '#!/bin/sh\n#@bundle\ntuish_need palette\n#@bundle-end\n:\n' > "$TMP/restore.sh"
_status "$TMP/restore.sh"
assert_eq "$st" 0 "restore: app bundles"
cp "$TMP/out" "$TMP/restore-bundled.sh"
_res=$( (
	_tuish_src_dir=HOSTSRC
	_tuish_mod_path=HOSTMOD
	. "$TMP/restore-bundled.sh"
	printf '%s|%s' "${_tuish_src_dir-unset}" "${_tuish_mod_path-unset}"
) ) || _res='subshell-failed'
assert_eq "$_res" 'HOSTSRC|HOSTMOD' \
	"restore: host module paths survive the prologue"

# ─── The parse check uses the artifact's shebang interpreter ────────────────
cat > "$TMP/bashapp.sh" <<'EOF'
#!/bin/bash
#@bundle
#@bundle-end
_ws=(a b)
[[ ${#_ws[@]} -eq 2 ]] && printf 'bash-ok'
EOF
_status "$TMP/bashapp.sh"
assert_eq "$st" 0 "shebang: a bash app bundles (parsed under bash)"
cp "$TMP/out" "$TMP/bashapp-bundled.sh"
if command -v bash >/dev/null 2>&1
then
	_res=$(bash "$TMP/bashapp-bundled.sh" 2>&1) || _res='run-failed'
else
	_res='no-bash'
fi
assert_eq "$_res" 'bash-ok' "shebang: the bundled bash app runs"

# ─── #@embed: a file is inlined inside its quoted heredoc ───────────────────
EMB="$TMP/embedmods"
mkdir -p "$EMB/py"
printf 'print("embedded-ok")\n' > "$EMB/py/prog.py"
cat > "$EMB/embedmod.sh" <<'EOF'
if test -n "${_tuish_embedmod_loaded:-}"; then return 0; fi
_tuish_embedmod_loaded=1
tuish_embedmod () {
cat <<'PY'
#@embed py/prog.py
PY
}
EOF
printf '#!/bin/sh\n#@bundle\ntuish_need embedmod\n#@bundle-end\ntuish_embedmod\n' > "$TMP/embedapp.sh"
_status --mod-dir "$EMB" "$TMP/embedapp.sh"
assert_eq "$st" 0 "embed: a module embedding a file bundles"
cp "$TMP/out" "$TMP/embed-bundled.sh"
case "$(cat "$TMP/embed-bundled.sh")" in
	*'print("embedded-ok")'*) present=yes ;;
	*) present=no ;;
esac
assert_eq "$present" "yes" "embed: the file content is in the artifact"
case "$(cat "$TMP/embed-bundled.sh")" in
	*'#@embed'*) directive=left ;;
	*) directive=gone ;;
esac
assert_eq "$directive" "gone" "embed: no directive survives"
_res=$($SH_CMD "$TMP/embed-bundled.sh" 2>&1) || _res='run-failed'
assert_eq "$_res" 'print("embedded-ok")' "embed: the enlarged heredoc still runs"

# The app body is scanned too; paths are relative to the app.
printf 'body-embedded\n' > "$TMP/bodydata.txt"
cat > "$TMP/bodyembed.sh" <<'EOF'
#!/bin/sh
#@bundle
#@bundle-end
cat <<'TXT'
#@embed bodydata.txt
TXT
EOF
_status "$TMP/bodyembed.sh"
assert_eq "$st" 0 "embed: the app body is scanned"
case "$(cat "$TMP/out")" in
	*body-embedded*) present=yes ;;
	*) present=no ;;
esac
assert_eq "$present" "yes" "embed: body-relative paths resolve"

# If the file is not beside the directive, the --mod-dir root is tried.
cat > "$TMP/fallbackapp.sh" <<'EOF'
#!/bin/sh
#@bundle
#@bundle-end
cat <<'TXT'
#@embed py/prog.py
TXT
EOF
_status --mod-dir "$EMB" "$TMP/fallbackapp.sh"
assert_eq "$st" 0 "embed: the --mod-dir root is a fallback"
case "$(cat "$TMP/out")" in
	*'print("embedded-ok")'*) present=yes ;;
	*) present=no ;;
esac
assert_eq "$present" "yes" "embed: a mod-dir-relative file resolves"

# ─── #@embed failure paths ──────────────────────────────────────────────────
cat > "$EMB/missmod.sh" <<'EOF'
if test -n "${_tuish_missmod_loaded:-}"; then return 0; fi
_tuish_missmod_loaded=1
tuish_missmod () {
cat <<'PY'
#@embed py/nope.py
PY
}
EOF
printf '#!/bin/sh\n#@bundle\ntuish_need missmod\n#@bundle-end\n:\n' > "$TMP/missapp.sh"
_status --mod-dir "$EMB" "$TMP/missapp.sh"
test "$st" -ne 0 && bad=yes || bad=no
assert_eq "$bad" "yes" "embed: a missing file is refused"
assert_contains "$(cat "$TMP/err")" 'cannot read embedded file' \
	"embed: the missing file is named"

cat > "$EMB/unqmod.sh" <<'EOF'
if test -n "${_tuish_unqmod_loaded:-}"; then return 0; fi
_tuish_unqmod_loaded=1
tuish_unqmod () {
cat <<PY
#@embed py/prog.py
PY
}
EOF
printf '#!/bin/sh\n#@bundle\ntuish_need unqmod\n#@bundle-end\n:\n' > "$TMP/unqapp.sh"
_status --mod-dir "$EMB" "$TMP/unqapp.sh"
test "$st" -ne 0 && bad=yes || bad=no
assert_eq "$bad" "yes" "embed: an unquoted heredoc is refused"
assert_contains "$(cat "$TMP/err")" 'quoted heredoc' \
	"embed: the unquoted heredoc is named"

printf 'safe\nPY\nmore\n' > "$EMB/py/collide.py"
cat > "$EMB/collmod.sh" <<'EOF'
if test -n "${_tuish_collmod_loaded:-}"; then return 0; fi
_tuish_collmod_loaded=1
tuish_collmod () {
cat <<'PY'
#@embed py/collide.py
PY
}
EOF
printf '#!/bin/sh\n#@bundle\ntuish_need collmod\n#@bundle-end\n:\n' > "$TMP/collapp.sh"
_status --mod-dir "$EMB" "$TMP/collapp.sh"
test "$st" -ne 0 && bad=yes || bad=no
assert_eq "$bad" "yes" "embed: a delimiter collision is refused"

cat > "$EMB/twicemod.sh" <<'EOF'
if test -n "${_tuish_twicemod_loaded:-}"; then return 0; fi
_tuish_twicemod_loaded=1
tuish_twicemod () {
cat <<'PY'
#@embed py/prog.py
PY
cat <<'PY'
#@embed py/prog.py
PY
}
EOF
printf '#!/bin/sh\n#@bundle\ntuish_need twicemod\n#@bundle-end\n:\n' > "$TMP/twiceapp.sh"
_status --mod-dir "$EMB" "$TMP/twiceapp.sh"
test "$st" -ne 0 && bad=yes || bad=no
assert_eq "$bad" "yes" "embed: embedding one file twice is refused"

# The header is kept verbatim and is not scanned; a directive there must not
# slip into the artifact.
printf '#!/bin/sh\n#@embed py/prog.py\n#@bundle\n#@bundle-end\n:\n' > "$TMP/hdrembed.sh"
_status "$TMP/hdrembed.sh"
test "$st" -ne 0 && bad=yes || bad=no
assert_eq "$bad" "yes" "embed: a header directive is refused"

test_summary
