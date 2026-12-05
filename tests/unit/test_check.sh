#!/bin/sh

# SPDX-FileCopyrightText: 2026 Jei Blanchard <jjb@eng.ufl.edu>
#
# SPDX-License-Identifier: ISC

# Unit tests for scripts/check-app.sh — source/artifact drift checks.

set -euf

TESTS_DIR="$(cd "$(dirname "$0")/.." && pwd)"
. "$TESTS_DIR/lib/test_framework.sh"

CHECK="$TESTS_DIR/../scripts/check-app.sh"
BUNDLE="$TESTS_DIR/../scripts/bundle.sh"
SRC_ABS=$(cd "$TESTS_DIR/../src" && pwd)
SH_CMD="${TUISH_TEST_SHELL:-sh}"

TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT

printf 'Unit tests: app drift checks (%s)\n' "$SH_CMD"

_status () {
	if $SH_CMD "$CHECK" "$@" > "$TMP/out" 2> "$TMP/err"
	then st=0
	else st=$?
	fi
}

# ─── Fixture: a module embedding one of two resource files ──────────────────
APP="$TMP/app"
mkdir -p "$APP/mods/py"
printf 'one\n' > "$APP/mods/py/one.py"
printf 'two\n' > "$APP/mods/py/two.py"
cat > "$APP/mods/appmod.sh" <<'EOF'
if test -n "${_tuish_appmod_loaded:-}"; then return 0; fi
_tuish_appmod_loaded=1
tuish_appmod () {
cat <<'PY'
#@embed py/one.py
PY
}
EOF
printf '#!/bin/sh\n#@bundle\ntuish_need appmod\n#@bundle-end\ntuish_appmod\n' > "$APP/app.sh"

_status "$APP/app.sh" --mod-dir "$APP/mods" --embed-root "$APP/mods/py"
test "$st" -ne 0 && bad=yes || bad=no
assert_eq "$bad" "yes" "coverage: an unembedded file fails the check"
assert_contains "$(cat "$TMP/err")" 'not embedded' "coverage: the finding is named"
assert_contains "$(cat "$TMP/err")" "$APP/mods/py/two.py" \
	"coverage: the unembedded file is named"
assert_eq "$(cat "$TMP/out")" "" "coverage: stdout stays empty"

# ─── With both embedded, the check is silent and succeeds ───────────────────
cat > "$APP/mods/appmod.sh" <<'EOF'
if test -n "${_tuish_appmod_loaded:-}"; then return 0; fi
_tuish_appmod_loaded=1
tuish_appmod () {
cat <<'PY'
#@embed py/one.py
PY
cat <<'PY'
#@embed py/two.py
PY
}
EOF
_status "$APP/app.sh" --mod-dir "$APP/mods" --embed-root "$APP/mods/py"
assert_eq "$st" 0 "coverage: full coverage passes"
assert_eq "$(cat "$TMP/out")" "" "coverage: success is quiet on stdout"
assert_eq "$(cat "$TMP/err")" "" "coverage: success is quiet on stderr"

# ─── More than one embed root ───────────────────────────────────────────────
mkdir -p "$APP/mods/data"
printf 'data\n' > "$APP/mods/data/blob.txt"
cat >> "$APP/mods/appmod.sh" <<'EOF'
tuish_appdata () {
cat <<'TXT'
#@embed data/blob.txt
TXT
}
EOF
_status "$APP/app.sh" --mod-dir "$APP/mods" \
	--embed-root "$APP/mods/py" --embed-root "$APP/mods/data"
assert_eq "$st" 0 "coverage: repeated --embed-root is honored"

# ─── A build warning is a finding ───────────────────────────────────────────
WARN="$TMP/warn"
mkdir -p "$WARN/mods"
cp "$SRC_ABS/palette.sh" "$WARN/mods/palette.sh"
printf '\n_tuish_palette_shadow=app\n' >> "$WARN/mods/palette.sh"
printf '#!/bin/sh\n#@bundle\ntuish_need palette\n#@bundle-end\n:\n' > "$WARN/app.sh"
_status "$WARN/app.sh" --mod-dir "$WARN/mods"
test "$st" -ne 0 && bad=yes || bad=no
assert_eq "$bad" "yes" "build warning: fails the check"
assert_contains "$(cat "$TMP/err")" 'wrote to stderr' \
	"build warning: the stderr finding is named"

# ─── A missing module is a build failure ────────────────────────────────────
printf '#!/bin/sh\n#@bundle\ntuish_need no_such\n#@bundle-end\n:\n' > "$TMP/broken.sh"
_status "$TMP/broken.sh"
test "$st" -ne 0 && bad=yes || bad=no
assert_eq "$bad" "yes" "missing module: fails the check"
assert_contains "$(cat "$TMP/err")" 'does not bundle' \
	"missing module: the build failure is named"

# ─── A missing embed root is an argument error ──────────────────────────────
_status "$APP/app.sh" --embed-root "$TMP/no-such-dir"
test "$st" -ne 0 && bad=yes || bad=no
assert_eq "$bad" "yes" "embed root: a missing directory is refused"
assert_contains "$(cat "$TMP/err")" 'no directory' \
	"embed root: the missing directory is named"

# ─── bundle --list-embeds reports the resolved set ──────────────────────────
if $SH_CMD "$BUNDLE" "$APP/app.sh" --mod-dir "$APP/mods" --list-embeds \
	> "$TMP/list" 2> "$TMP/err"
then st=0
else st=$?
fi
assert_eq "$st" 0 "list-embeds: succeeds"
assert_contains "$(cat "$TMP/list")" "$APP/mods/py/one.py" \
	"list-embeds: the first file is listed"
assert_contains "$(cat "$TMP/list")" "$APP/mods/data/blob.txt" \
	"list-embeds: the second root's file is listed"
case "$(cat "$TMP/list")" in
	*'#@bundle'*) artifact=yes ;;
	*) artifact=no ;;
esac
assert_eq "$artifact" "no" "list-embeds: the artifact is not printed"

test_summary
