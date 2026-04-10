# Sophos Killer Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Build a minimal shell-based `sophos-killer` Homebrew tap package that force-kills `com.sophos.endpoint.scanextension` every second and can run as a root-owned `brew services` service.

**Architecture:** A single POSIX shell script owns the runtime loop, command overrides for safe tests, `kill -9`, logging, and single-iteration test mode. A Homebrew formula installs the script and defines a root-required service using Homebrew's `service do` block. A README documents tap, install, service, log, and uninstall commands.

**Tech Stack:** POSIX `sh`, macOS system tools (`/usr/bin/pgrep`, `/bin/kill`, `/bin/sleep`, `/bin/date`), Homebrew formula Ruby DSL, shell integration tests.

---

## File Structure

- Create `bin/sophos-killer`: Runtime script. It owns defaults, command overrides, one process scan, logging, signal traps, run-once mode, and the infinite service loop.
- Create `test/sophos-killer-test.sh`: Safe shell test runner. It creates fake `pgrep`, `kill`, `sleep`, and `date` helpers so tests never target real Sophos processes.
- Create `Formula/sophos-killer.rb`: Homebrew tap formula. It installs `bin/sophos-killer`, declares a root-required kept-alive service, routes logs to Homebrew's `var/log`, and includes a safe formula test with fake commands.
- Create `README.md`: User-facing install and service documentation. It uses the explicit tap URL because `brew tap picone/sophos-killer` alone maps to `picone/homebrew-sophos-killer`.
- Modify `docs/superpowers/specs/2026-04-10-sophos-killer-design.md`: Keep the tap command aligned with the actual repository name and Homebrew tap behavior.

---

### Task 1: Add Failing Shell Behavior Tests

**Files:**
- Create: `test/sophos-killer-test.sh`
- Test: `test/sophos-killer-test.sh`

- [ ] **Step 1: Write the failing shell test**

Create `test/sophos-killer-test.sh` with this complete content:

```sh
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
assert_contains "$STDOUT" "force-killing target=com.sophos.endpoint.scanextension pid=123"
assert_contains "$STDOUT" "force-killing target=com.sophos.endpoint.scanextension pid=456"
assert_contains "$STDOUT" "single-iteration complete target=com.sophos.endpoint.scanextension"

pass "sophos-killer force-kills matching processes safely"
```

- [ ] **Step 2: Make the test executable**

Run:

```sh
chmod +x test/sophos-killer-test.sh
```

Expected: command exits `0`.

- [ ] **Step 3: Run the test and verify it fails for the missing implementation**

Run:

```sh
./test/sophos-killer-test.sh
```

Expected: command exits `1` and prints:

```text
not ok - expected executable script at /Users/cj.he/repo/github.com/picone/sophos-killer/bin/sophos-killer
```

- [ ] **Step 4: Commit the failing test**

Run:

```sh
git add test/sophos-killer-test.sh
git commit -m "test: add sophos killer shell behavior test"
```

Expected: commit succeeds.

---

### Task 2: Implement The Runtime Shell Script

**Files:**
- Create: `bin/sophos-killer`
- Test: `test/sophos-killer-test.sh`

- [ ] **Step 1: Create the minimal runtime implementation**

Create `bin/sophos-killer` with this complete content:

```sh
#!/bin/sh
set -u

TARGET_PROCESS="${SOPHOS_KILLER_TARGET:-com.sophos.endpoint.scanextension}"
INTERVAL="${SOPHOS_KILLER_INTERVAL:-1}"
PGREP_BIN="${SOPHOS_KILLER_PGREP:-/usr/bin/pgrep}"
KILL_BIN="${SOPHOS_KILLER_KILL:-/bin/kill}"
SLEEP_BIN="${SOPHOS_KILLER_SLEEP:-/bin/sleep}"
DATE_BIN="${SOPHOS_KILLER_DATE:-/bin/date}"
RUN_ONCE="${SOPHOS_KILLER_RUN_ONCE:-0}"

timestamp() {
  "$DATE_BIN" '+%Y-%m-%dT%H:%M:%S%z'
}

log() {
  printf '%s %s\n' "$(timestamp)" "$*"
}

kill_matches() {
  pids=$("$PGREP_BIN" -x "$TARGET_PROCESS" 2>/dev/null || true)
  [ -n "$pids" ] || return 0

  for pid in $pids; do
    log "force-killing target=${TARGET_PROCESS} pid=${pid}"
    "$KILL_BIN" -9 "$pid" || log "failed force-killing target=${TARGET_PROCESS} pid=${pid}"
  done
}

stop() {
  log "stopping target=${TARGET_PROCESS}"
  exit 0
}

trap stop INT TERM

log "starting target=${TARGET_PROCESS} interval=${INTERVAL}s"

while :; do
  kill_matches

  if [ "$RUN_ONCE" = "1" ]; then
    log "single-iteration complete target=${TARGET_PROCESS}"
    exit 0
  fi

  "$SLEEP_BIN" "$INTERVAL"
done
```

- [ ] **Step 2: Make the runtime script executable**

Run:

```sh
chmod +x bin/sophos-killer
```

Expected: command exits `0`.

- [ ] **Step 3: Run the shell behavior test and verify it passes**

Run:

```sh
./test/sophos-killer-test.sh
```

Expected: command exits `0` and prints:

```text
ok - sophos-killer force-kills matching processes safely
```

- [ ] **Step 4: Commit the runtime implementation**

Run:

```sh
git add bin/sophos-killer test/sophos-killer-test.sh
git commit -m "feat: add sophos killer runtime script"
```

Expected: commit succeeds.

---

### Task 3: Add The Homebrew Formula

**Files:**
- Create: `Formula/sophos-killer.rb`
- Test: `Formula/sophos-killer.rb`

- [ ] **Step 1: Run the formula syntax check and verify it fails before the formula exists**

Run:

```sh
ruby -c Formula/sophos-killer.rb
```

Expected: command exits non-zero because `Formula/sophos-killer.rb` does not exist.

- [ ] **Step 2: Create the formula**

Create `Formula/sophos-killer.rb` with this complete content:

```ruby
class SophosKiller < Formula
  desc "Force-kill the Sophos Endpoint scan extension"
  homepage "https://github.com/picone/sophos-killer"
  url "https://github.com/picone/sophos-killer.git", branch: "main"
  version "0.1.0"
  license "MIT"

  def install
    bin.install "bin/sophos-killer"
  end

  service do
    run opt_bin/"sophos-killer"
    keep_alive true
    require_root true
    environment_variables PATH: std_service_path_env
    log_path var/"log/sophos-killer.log"
    error_log_path var/"log/sophos-killer.err.log"
  end

  test do
    pgrep = testpath/"pgrep"
    kill = testpath/"kill"
    date = testpath/"date"
    kill_log = testpath/"kill.log"

    pgrep.write <<~SH
      #!/bin/sh
      printf '4242\\n'
    SH

    kill.write <<~SH
      #!/bin/sh
      printf '%s\\n' "\\$*" >> "#{kill_log}"
    SH

    date.write <<~SH
      #!/bin/sh
      printf '2026-04-10T00:00:00+0800\\n'
    SH

    chmod 0755, [pgrep, kill, date]

    with_env(
      "SOPHOS_KILLER_RUN_ONCE" => "1",
      "SOPHOS_KILLER_PGREP" => pgrep.to_s,
      "SOPHOS_KILLER_KILL" => kill.to_s,
      "SOPHOS_KILLER_DATE" => date.to_s,
    ) do
      system bin/"sophos-killer"
    end

    assert_equal "-9 4242\n", kill_log.read
  end
end
```

- [ ] **Step 3: Run the formula syntax check and verify it passes**

Run:

```sh
ruby -c Formula/sophos-killer.rb
```

Expected: command exits `0` and prints:

```text
Syntax OK
```

- [ ] **Step 4: Run Homebrew audit for the formula**

Run:

```sh
brew audit --strict --formula Formula/sophos-killer.rb
```

Expected: command exits `0`, or reports only a warning about using a branch source URL in a non-core tap. If it reports a syntax, service, install, or style error, fix the formula and rerun this step.

- [ ] **Step 5: Commit the formula**

Run:

```sh
git add Formula/sophos-killer.rb
git commit -m "feat: add Homebrew formula"
```

Expected: commit succeeds.

---

### Task 4: Add User Documentation

**Files:**
- Create: `README.md`
- Modify: `docs/superpowers/specs/2026-04-10-sophos-killer-design.md`

- [ ] **Step 1: Create the README**

Create `README.md` with this complete content:

````md
# sophos-killer

Minimal macOS helper that force-kills `com.sophos.endpoint.scanextension`.

The service is intentionally blunt: it checks once per second and sends
`kill -9` to every exact-name match.

## Install

Because this repository is named `sophos-killer`, pass the repository URL when
tapping it:

```sh
brew tap picone/sophos-killer https://github.com/picone/sophos-killer
brew install sophos-killer
```

If this tap is later published as `picone/homebrew-sophos-killer`, the tap step
can be shortened to:

```sh
brew tap picone/sophos-killer
```

## Run As A Service

The service needs root because it kills a root-owned Sophos process:

```sh
sudo brew services start sophos-killer
```

Stop or restart it with:

```sh
sudo brew services stop sophos-killer
sudo brew services restart sophos-killer
```

Check service state with:

```sh
brew services list
```

## Logs

Homebrew writes service logs to:

```text
$(brew --prefix)/var/log/sophos-killer.log
$(brew --prefix)/var/log/sophos-killer.err.log
```

## Upgrade

```sh
brew update
brew upgrade sophos-killer
sudo brew services restart sophos-killer
```

## Uninstall

```sh
sudo brew services stop sophos-killer
brew uninstall sophos-killer
brew untap picone/sophos-killer
```

## Development Test

The shell test uses fake `pgrep`, `kill`, `sleep`, and `date` commands. It does
not target real Sophos processes.

```sh
./test/sophos-killer-test.sh
```
````

- [ ] **Step 2: Verify README commands mention root service start**

Run:

```sh
grep -F "sudo brew services start sophos-killer" README.md
```

Expected: command exits `0` and prints the matching line.

- [ ] **Step 3: Verify the spec tap command matches the README**

Run:

```sh
grep -F "brew tap picone/sophos-killer https://github.com/picone/sophos-killer" README.md docs/superpowers/specs/2026-04-10-sophos-killer-design.md
```

Expected: command exits `0` and prints one matching line from each file.

- [ ] **Step 4: Commit the documentation**

Run:

```sh
git add README.md docs/superpowers/specs/2026-04-10-sophos-killer-design.md
git commit -m "docs: add install and service instructions"
```

Expected: commit succeeds.

---

### Task 5: Final Verification

**Files:**
- Verify: `bin/sophos-killer`
- Verify: `test/sophos-killer-test.sh`
- Verify: `Formula/sophos-killer.rb`
- Verify: `README.md`
- Verify: `docs/superpowers/specs/2026-04-10-sophos-killer-design.md`

- [ ] **Step 1: Run the shell behavior test**

Run:

```sh
./test/sophos-killer-test.sh
```

Expected: command exits `0` and prints:

```text
ok - sophos-killer force-kills matching processes safely
```

- [ ] **Step 2: Run shell syntax check**

Run:

```sh
sh -n bin/sophos-killer test/sophos-killer-test.sh
```

Expected: command exits `0`.

- [ ] **Step 3: Run formula syntax check**

Run:

```sh
ruby -c Formula/sophos-killer.rb
```

Expected: command exits `0` and prints:

```text
Syntax OK
```

- [ ] **Step 4: Run Homebrew audit**

Run:

```sh
brew audit --strict --formula Formula/sophos-killer.rb
```

Expected: command exits `0`, or reports only a warning about using a branch source URL in a non-core tap. If it reports a syntax, service, install, or style error, fix the formula and rerun this step.

- [ ] **Step 5: Review git state**

Run:

```sh
git status --short
```

Expected: command prints no file changes.
