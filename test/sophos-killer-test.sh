#!/bin/sh
set -eu

ROOT_DIR=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
SCRIPT="$ROOT_DIR/bin/sophos-killer"
TMP_ROOT="${TMPDIR:-/tmp}/sophos-killer-test.$$"

fail() {
  printf 'not ok - %s\n' "$*" >&2
  exit 1
}

pass() {
  printf 'ok - %s\n' "$*"
}

assert_file_equals() {
  file=$1
  expected=$2
  [ -f "$file" ] || fail "expected $file to exist"
  actual=$(cat "$file")
  [ "$actual" = "$expected" ] || fail "expected $file to contain [$expected], got [$actual]"
}

assert_contains() {
  file=$1
  needle=$2
  grep -F -- "$needle" "$file" >/dev/null || fail "expected $file to contain [$needle]"
}

[ -x "$SCRIPT" ] || fail "expected executable script at $SCRIPT"

mkdir -p "$TMP_ROOT"
trap 'rm -rf "$TMP_ROOT"' EXIT HUP INT TERM

PGREP_ARGS="$TMP_ROOT/pgrep.args"
KILL_ARGS="$TMP_ROOT/kill.args"
SLEEP_ARGS="$TMP_ROOT/sleep.args"
STDOUT="$TMP_ROOT/stdout"

cat >"$TMP_ROOT/pgrep" <<'SH'
#!/bin/sh
printf '%s\n' "$*" > "$SOPHOS_KILLER_TEST_PGREP_ARGS"
printf '123\n456\n'
SH

cat >"$TMP_ROOT/kill" <<'SH'
#!/bin/sh
printf '%s\n' "$*" >> "$SOPHOS_KILLER_TEST_KILL_ARGS"
SH

cat >"$TMP_ROOT/sleep" <<'SH'
#!/bin/sh
printf '%s\n' "$*" >> "$SOPHOS_KILLER_TEST_SLEEP_ARGS"
SH

cat >"$TMP_ROOT/date" <<'SH'
#!/bin/sh
printf '2026-04-10T00:00:00+0800\n'
SH

chmod +x "$TMP_ROOT/pgrep" "$TMP_ROOT/kill" "$TMP_ROOT/sleep" "$TMP_ROOT/date"

SOPHOS_KILLER_RUN_ONCE=1 \
SOPHOS_KILLER_PGREP="$TMP_ROOT/pgrep" \
SOPHOS_KILLER_KILL="$TMP_ROOT/kill" \
SOPHOS_KILLER_SLEEP="$TMP_ROOT/sleep" \
SOPHOS_KILLER_DATE="$TMP_ROOT/date" \
SOPHOS_KILLER_TEST_PGREP_ARGS="$PGREP_ARGS" \
SOPHOS_KILLER_TEST_KILL_ARGS="$KILL_ARGS" \
SOPHOS_KILLER_TEST_SLEEP_ARGS="$SLEEP_ARGS" \
"$SCRIPT" >"$STDOUT"

assert_file_equals "$PGREP_ARGS" "-x com.sophos.endpoint.scanextension"
assert_file_equals "$KILL_ARGS" "-9 123
-9 456"

[ ! -f "$SLEEP_ARGS" ] || fail "single-iteration mode should exit before sleeping"

assert_contains "$STDOUT" "starting target=com.sophos.endpoint.scanextension interval=1s"
assert_contains "$STDOUT" "2026-04-10T00:00:00+0800"
assert_contains "$STDOUT" "force-killing target=com.sophos.endpoint.scanextension pid=123"
assert_contains "$STDOUT" "force-killing target=com.sophos.endpoint.scanextension pid=456"
assert_contains "$STDOUT" "single-iteration complete target=com.sophos.endpoint.scanextension"

pass "sophos-killer force-kills matching processes safely"
