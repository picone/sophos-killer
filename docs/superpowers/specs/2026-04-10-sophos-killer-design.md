# Sophos Killer Design

## Goal

Create a minimal macOS utility that continuously terminates the
`com.sophos.endpoint.scanextension` process. The tool should be installed with
Homebrew from this tap and run persistently through `brew services` with root
privileges.

## User Experience

The intended install and service flow is:

```sh
brew tap picone/sophos-killer https://github.com/picone/sophos-killer
brew install picone/sophos-killer/sophos-killer
sudo brew services start picone/sophos-killer/sophos-killer
```

Operational commands should also be documented:

```sh
sudo brew services stop picone/sophos-killer/sophos-killer
sudo brew services restart picone/sophos-killer/sophos-killer
brew upgrade picone/sophos-killer/sophos-killer
```

The first `brew tap` step is required because the formula is hosted in this tap,
not in `homebrew/core`. The explicit GitHub URL avoids Homebrew's one-argument
tap shortcut, which would look for `picone/homebrew-sophos-killer`.

## Architecture

Use a simple shell script as the runtime program. The script loops forever, once
per second, performing an exact full-argument match against the literal bundle
identifier `com.sophos.endpoint.scanextension` and force-killing any matches.

The Homebrew formula installs that script as the `sophos-killer` executable. The
formula defines a Homebrew service with `require_root true` so Homebrew prompts
users toward `sudo brew services start picone/sophos-killer/sophos-killer`. The
service runs the installed executable from Homebrew's stable `opt_bin` path and
uses `keep_alive true` so launchd restarts it if it exits unexpectedly.

## Process Handling

The script should use macOS system tools only:

- `/usr/bin/pgrep -f -x` with the bundle identifier escaped so the literal
  `com.sophos.endpoint.scanextension` string matches process arguments exactly.
- `/bin/kill -9` to force-kill every matching PID. The script must not attempt a
  graceful termination first.
- `/bin/sleep 1` between iterations.

No external Homebrew runtime dependencies are needed.

## Logging

The script should print concise timestamped messages only when it finds and
attempts to terminate matching processes, plus startup/shutdown messages. The
Homebrew service should route stdout and stderr to files under Homebrew's
`var/log` directory so service behavior can be inspected without adding a
custom logging system.

## Files

The implementation will create:

- `bin/sophos-killer` for the runtime shell script.
- `Formula/sophos-killer.rb` for the Homebrew tap formula.
- `README.md` for install, service, logs, and uninstall instructions.
- `test/sophos-killer-test.sh` for safe shell-level behavior tests that do not
  target real Sophos processes.

## Testing And Verification

Testing should avoid killing real Sophos processes during development. The shell
script should be structured so the process lookup, kill command, and sleep
command can be overridden by environment variables in tests. Tests can then use
fixture commands or temporary helper scripts to verify:

- The default target process name is `com.sophos.endpoint.scanextension`.
- The default interval is one second.
- A matching PID receives a `kill -9` request.
- No graceful kill request is issued before `kill -9`.
- A single-iteration mode exists for tests and manual verification.

Formula verification should include Homebrew syntax/audit checks where possible
and a formula test that exercises the installed executable in a safe mode rather
than killing real processes.

## Scope

This design intentionally excludes a compiled daemon, configuration files,
interactive UI, process allowlists, and automatic tap publication. Those can be
added later if the utility grows beyond a simple kill loop.
