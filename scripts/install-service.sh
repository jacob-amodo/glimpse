#!/bin/sh
# Builds glimpse and installs it for this user:
#   - the daemon as a launchd LaunchAgent (starts at login, restarted if it dies)
#   - the CLI as ~/.local/bin/glimpse
#   - the Claude skill as ~/.claude/skills/glimpse
# Re-run after pulling changes. Undo with scripts/uninstall-service.sh.
set -eu

label=com.amodo.glimpse
repo=$(cd "$(dirname "$0")/.." && pwd)
plist="$HOME/Library/LaunchAgents/$label.plist"
state_dir="$HOME/.glimpse"
release="$repo/_build/prod/rel/glimpse/bin/glimpse"
export PATH="$HOME/.asdf/shims:$PATH"

cd "$repo"
MIX_ENV=prod mix deps.get --only prod
MIX_ENV=prod mix release --overwrite
MIX_ENV=prod mix escript.build

mkdir -p "$state_dir" "$HOME/.local/bin" "$HOME/.claude/skills" "$HOME/Library/LaunchAgents"
chmod 700 "$state_dir"
ln -sfn "$repo/bin/glimpse" "$HOME/.local/bin/glimpse"
ln -sfn "$repo/skill/glimpse" "$HOME/.claude/skills/glimpse"

cat > "$plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>Label</key><string>$label</string>
  <key>ProgramArguments</key>
  <array><string>$release</string><string>start</string></array>
  <key>EnvironmentVariables</key>
  <dict><key>GLIMPSE_ENV_FILE</key><string>$repo/.env</string></dict>
  <key>RunAtLoad</key><true/>
  <key>KeepAlive</key><true/>
  <key>ProcessType</key><string>Interactive</string>
  <key>LimitLoadToSessionType</key><string>Aqua</string>
  <key>StandardOutPath</key><string>$state_dir/daemon.log</string>
  <key>StandardErrorPath</key><string>$state_dir/daemon.log</string>
</dict>
</plist>
PLIST

domain="gui/$(id -u)"
launchctl bootout "$domain/$label" 2>/dev/null || true

# bootout returns before the old daemon has stopped; bootstrap fails with
# "Bootstrap failed: 5" until it has. Wait up to 10 s.
i=0
while launchctl print "$domain/$label" >/dev/null 2>&1; do
  i=$((i + 1))
  if [ "$i" -ge 20 ]; then
    echo "old daemon did not stop; try again" >&2
    exit 1
  fi
  sleep 0.5
done
launchctl bootstrap "$domain" "$plist"

# Wait up to 10 s for the daemon to answer.
i=0
until "$repo/bin/glimpse" ping >/dev/null 2>&1; do
  i=$((i + 1))
  if [ "$i" -ge 20 ]; then
    echo "daemon did not start; see $state_dir/daemon.log" >&2
    exit 1
  fi
  sleep 0.5
done
echo "glimpse daemon running ($label); CLI at ~/.local/bin/glimpse"
