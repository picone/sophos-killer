#!/bin/sh
set -eu

ROOT_DIR=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
SCRIPT="$ROOT_DIR/bin/sophos-killer"
TMP_ROOT="${TMPDIR:-/tmp}/sophos-killer-test.$$"
TEST_CASE="${SOPHOS_KILLER_TEST_CASE:-all}"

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

make_fake_command() {
  path=$1
  mkdir -p "$(dirname -- "$path")"
  cat >"$path"
  chmod +x "$path"
}

run_test_case() {
  case_name=$1
  shift
  if [ "$TEST_CASE" = "all" ] || [ "$TEST_CASE" = "$case_name" ]; then
    "$@"
  fi
}

setup_scenario() {
  scenario_name=$1
  SCENARIO_ROOT="$TMP_ROOT/$scenario_name"
  mkdir -p "$SCENARIO_ROOT"
  PGREP_ARGS="$SCENARIO_ROOT/pgrep.args"
  KILL_ARGS="$SCENARIO_ROOT/kill.args"
  SLEEP_ARGS="$SCENARIO_ROOT/sleep.args"
  STDOUT="$SCENARIO_ROOT/stdout"
}

test_happy_path() {
  setup_scenario happy

  make_fake_command "$SCENARIO_ROOT/pgrep" <<'SH'
#!/bin/sh
printf '%s\n' "$*" > "$SOPHOS_KILLER_TEST_PGREP_ARGS"
printf '123\n456\n'
SH

  make_fake_command "$SCENARIO_ROOT/kill" <<'SH'
#!/bin/sh
printf '%s\n' "$*" >> "$SOPHOS_KILLER_TEST_KILL_ARGS"
SH

  make_fake_command "$SCENARIO_ROOT/sleep" <<'SH'
#!/bin/sh
printf '%s\n' "$*" >> "$SOPHOS_KILLER_TEST_SLEEP_ARGS"
SH

  make_fake_command "$SCENARIO_ROOT/date" <<'SH'
#!/bin/sh
printf '2026-04-10T00:00:00+0800\n'
SH

  SOPHOS_KILLER_RUN_ONCE=1 \
  SOPHOS_KILLER_PGREP="$SCENARIO_ROOT/pgrep" \
  SOPHOS_KILLER_KILL="$SCENARIO_ROOT/kill" \
  SOPHOS_KILLER_SLEEP="$SCENARIO_ROOT/sleep" \
  SOPHOS_KILLER_DATE="$SCENARIO_ROOT/date" \
  SOPHOS_KILLER_TEST_PGREP_ARGS="$PGREP_ARGS" \
  SOPHOS_KILLER_TEST_KILL_ARGS="$KILL_ARGS" \
  SOPHOS_KILLER_TEST_SLEEP_ARGS="$SLEEP_ARGS" \
  "$SCRIPT" >"$STDOUT"

  assert_file_equals "$PGREP_ARGS" "-f -x com\\.sophos\\.endpoint\\.scanextension"
  assert_file_equals "$KILL_ARGS" "-9 123
-9 456"
  [ ! -f "$SLEEP_ARGS" ] || fail "single-iteration mode should exit before sleeping"
  assert_contains "$STDOUT" "starting target=com.sophos.endpoint.scanextension interval=1s"
  assert_contains "$STDOUT" "2026-04-10T00:00:00+0800"
  assert_contains "$STDOUT" "force-killing target=com.sophos.endpoint.scanextension pid=123"
  assert_contains "$STDOUT" "force-killing target=com.sophos.endpoint.scanextension pid=456"
  assert_contains "$STDOUT" "single-iteration complete target=com.sophos.endpoint.scanextension"

  pass "sophos-killer force-kills matching processes safely"
}

test_pgrep_failure() {
  setup_scenario pgrep-failure

  make_fake_command "$SCENARIO_ROOT/pgrep" <<'SH'
#!/bin/sh
printf '%s\n' "$*" > "$SOPHOS_KILLER_TEST_PGREP_ARGS"
exit 2
SH

  make_fake_command "$SCENARIO_ROOT/kill" <<'SH'
#!/bin/sh
printf '%s\n' "$*" >> "$SOPHOS_KILLER_TEST_KILL_ARGS"
SH

  make_fake_command "$SCENARIO_ROOT/sleep" <<'SH'
#!/bin/sh
printf '%s\n' "$*" >> "$SOPHOS_KILLER_TEST_SLEEP_ARGS"
SH

  make_fake_command "$SCENARIO_ROOT/date" <<'SH'
#!/bin/sh
printf '2026-04-10T00:00:00+0800\n'
SH

  if SOPHOS_KILLER_RUN_ONCE=1 \
    SOPHOS_KILLER_PGREP="$SCENARIO_ROOT/pgrep" \
    SOPHOS_KILLER_KILL="$SCENARIO_ROOT/kill" \
    SOPHOS_KILLER_SLEEP="$SCENARIO_ROOT/sleep" \
    SOPHOS_KILLER_DATE="$SCENARIO_ROOT/date" \
    SOPHOS_KILLER_TEST_PGREP_ARGS="$PGREP_ARGS" \
    SOPHOS_KILLER_TEST_KILL_ARGS="$KILL_ARGS" \
    SOPHOS_KILLER_TEST_SLEEP_ARGS="$SLEEP_ARGS" \
    "$SCRIPT" >"$STDOUT" 2>&1
  then
    status=0
  else
    status=$?
  fi

  [ "$status" -eq 2 ] || fail "expected exit 2 from pgrep failure, got $status"
  assert_file_equals "$PGREP_ARGS" "-f -x com\\.sophos\\.endpoint\\.scanextension"
  [ ! -f "$KILL_ARGS" ] || fail "pgrep failure should not reach kill"
  [ ! -f "$SLEEP_ARGS" ] || fail "pgrep failure should not reach sleep"
  assert_contains "$STDOUT" "pgrep failed target=com.sophos.endpoint.scanextension status=2"

  pass "sophos-killer surfaces unexpected pgrep failures"
}

test_sleep_failure() {
  setup_scenario sleep-failure

  make_fake_command "$SCENARIO_ROOT/pgrep" <<'SH'
#!/bin/sh
printf '%s\n' "$*" > "$SOPHOS_KILLER_TEST_PGREP_ARGS"
exit 1
SH

  make_fake_command "$SCENARIO_ROOT/kill" <<'SH'
#!/bin/sh
printf '%s\n' "$*" >> "$SOPHOS_KILLER_TEST_KILL_ARGS"
SH

  make_fake_command "$SCENARIO_ROOT/sleep" <<'SH'
#!/bin/sh
printf '%s\n' "$*" >> "$SOPHOS_KILLER_TEST_SLEEP_ARGS"
exit 64
SH

  make_fake_command "$SCENARIO_ROOT/date" <<'SH'
#!/bin/sh
printf '2026-04-10T00:00:00+0800\n'
SH

  SOPHOS_KILLER_PGREP="$SCENARIO_ROOT/pgrep" \
  SOPHOS_KILLER_KILL="$SCENARIO_ROOT/kill" \
  SOPHOS_KILLER_SLEEP="$SCENARIO_ROOT/sleep" \
  SOPHOS_KILLER_DATE="$SCENARIO_ROOT/date" \
  SOPHOS_KILLER_TEST_PGREP_ARGS="$PGREP_ARGS" \
  SOPHOS_KILLER_TEST_KILL_ARGS="$KILL_ARGS" \
  SOPHOS_KILLER_TEST_SLEEP_ARGS="$SLEEP_ARGS" \
  "$SCRIPT" >"$STDOUT" 2>&1 &
  script_pid=$!

  waited=0
  while kill -0 "$script_pid" 2>/dev/null; do
    if [ "$waited" -ge 2 ]; then
      break
    fi
    /bin/sleep 1
    waited=$((waited + 1))
  done

  if kill -0 "$script_pid" 2>/dev/null; then
    kill "$script_pid" 2>/dev/null || true
    wait "$script_pid" 2>/dev/null || true
    fail "expected script to exit 64 on sleep failure, but it kept running"
  fi

  if wait "$script_pid"; then
    status=0
  else
    status=$?
  fi
  [ "$status" -eq 64 ] || fail "expected exit 64 from sleep failure, got $status"
  assert_file_equals "$PGREP_ARGS" "-f -x com\\.sophos\\.endpoint\\.scanextension"
  assert_file_equals "$SLEEP_ARGS" "1"
  assert_contains "$STDOUT" "sleep failed interval=1 status=64"

  pass "sophos-killer surfaces sleep failures"
}

[ -x "$SCRIPT" ] || fail "expected executable script at $SCRIPT"

mkdir -p "$TMP_ROOT"
trap 'rm -rf "$TMP_ROOT"' EXIT HUP INT TERM

run_test_case happy-path test_happy_path
run_test_case pgrep-failure test_pgrep_failure
run_test_case sleep-failure test_sleep_failure
