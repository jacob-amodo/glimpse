#!/bin/sh
# Builds claude-display and installs it for this user:
#   - the daemon as a launchd LaunchAgent (starts at login, restarted if it dies)
#   - the CLI as ~/.local/bin/claude-display
#   - the Claude skill as ~/.claude/skills/claude-display
# Re-run after pulling changes. Undo with scripts/uninstall-service.sh.
set -eu

label=com.amodo.claude-display
repo=$(cd "$(dirname "$0")/.." && pwd)
plist="$HOME/Library/LaunchAgents/$label.plist"
state_dir="$HOME/.claude-display"
release="$repo/_build/prod/rel/claude_display/bin/claude_display"
export PATH="$HOME/.asdf/shims:$PATH"

cd "$repo"
MIX_ENV=prod mix deps.get --only prod
MIX_ENV=prod mix release --overwrite
MIX_ENV=prod mix escript.build

mkdir -p "$state_dir" "$HOME/.local/bin" "$HOME/.claude/skills" "$HOME/Library/LaunchAgents"
chmod 700 "$state_dir"
ln -sfn "$repo/bin/claude-display" "$HOME/.local/bin/claude-display"
ln -sfn "$repo/skill/claude-display" "$HOME/.claude/skills/claude-display"

cat > "$plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>Label</key><string>$label</string>
  <key>ProgramArguments</key>
  <array><string>$release</string><string>start</string></array>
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
launchctl bootstrap "$domain" "$plist"

# Wait up to 10 s for the daemon to answer.
i=0
until "$repo/bin/claude-display" ping >/dev/null 2>&1; do
  i=$((i + 1))
  if [ "$i" -ge 20 ]; then
    echo "daemon did not start; see $state_dir/daemon.log" >&2
    exit 1
  fi
  sleep 0.5
done
echo "claude-display daemon running ($label); CLI at ~/.local/bin/claude-display"
