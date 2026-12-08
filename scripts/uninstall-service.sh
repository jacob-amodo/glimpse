#!/bin/sh
# Stops the glimpse daemon and removes what install-service.sh added.
# Leaves ~/.glimpse/daemon.log in place.
set -eu

label=com.amodo.glimpse
launchctl bootout "gui/$(id -u)/$label" 2>/dev/null || true
rm -f "$HOME/Library/LaunchAgents/$label.plist"
rm -f "$HOME/.local/bin/glimpse" "$HOME/.claude/skills/glimpse"
echo "glimpse uninstalled"
