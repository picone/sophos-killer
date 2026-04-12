# sophos-killer

Minimal macOS helper that force-kills `com.sophos.endpoint.scanextension`.

The service is intentionally blunt: it checks once per second and sends
`kill -9` to every process whose full argument list exactly matches the literal
`com.sophos.endpoint.scanextension` bundle identifier.

## Install

Because this repository is named `sophos-killer`, pass the repository URL when
tapping it:

```sh
brew tap picone/sophos-killer https://github.com/picone/sophos-killer
brew install picone/sophos-killer/sophos-killer
```

If this tap is later published as `picone/homebrew-sophos-killer`, the tap step
can be shortened to:

```sh
brew tap picone/sophos-killer
```

## Run As A Service

The service needs root because it kills a root-owned Sophos process:

```sh
sudo brew services start picone/sophos-killer/sophos-killer
```

Stop or restart it with:

```sh
sudo brew services stop picone/sophos-killer/sophos-killer
sudo brew services restart picone/sophos-killer/sophos-killer
```

Check service state with:

```sh
sudo brew services info picone/sophos-killer/sophos-killer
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
brew upgrade picone/sophos-killer/sophos-killer
sudo brew services restart picone/sophos-killer/sophos-killer
```

## Uninstall

```sh
sudo brew services stop picone/sophos-killer/sophos-killer
brew uninstall picone/sophos-killer/sophos-killer
brew untap picone/sophos-killer
```

## Development Test

The shell test uses fake `pgrep`, `kill`, `sleep`, and `date` commands. It does
not target real Sophos processes.

```sh
./test/sophos-killer-test.sh
```
