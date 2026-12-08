#!/bin/sh
# Stops the claude-display daemon and removes what install-service.sh added.
# Leaves ~/.claude-display/daemon.log in place.
set -eu

label=com.amodo.claude-display
launchctl bootout "gui/$(id -u)/$label" 2>/dev/null || true
rm -f "$HOME/Library/LaunchAgents/$label.plist"
rm -f "$HOME/.local/bin/claude-display" "$HOME/.claude/skills/claude-display"
echo "claude-display uninstalled"
