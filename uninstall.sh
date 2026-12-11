#!/bin/sh
# Stop the listener (it sends OFFICE_OFF on the way out) and remove it.
#   ./uninstall.sh              keep the Bark key in the keychain
#   ./uninstall.sh --remove-key also delete the Bark key
set -eu

LABEL=local.office-focus-listener
SERVICE=local.office-focus-listener.bark
APP_DIR="$HOME/Library/Application Support/OfficeFocusListener"
PLIST="$HOME/Library/LaunchAgents/$LABEL.plist"
DOMAIN="gui/$(id -u)"

case "${1:-}" in
  ""|--remove-key) ;;
  *) echo "usage: $0 [--remove-key]" >&2; exit 2 ;;
esac

if launchctl print "$DOMAIN/$LABEL" >/dev/null 2>&1; then
  launchctl bootout "$DOMAIN/$LABEL" || true
  echo "launchd:    stopped $LABEL"
fi
if [ -f "$PLIST" ]; then
  rm -f "$PLIST"
  echo "launchd:    removed $PLIST"
fi
if [ -d "$APP_DIR" ]; then
  rm -rf "$APP_DIR"
  echo "binary:     removed $APP_DIR"
fi
if [ "${1:-}" = "--remove-key" ]; then
  security delete-generic-password -s "$SERVICE" -a device-key >/dev/null 2>&1 \
    && echo "keychain:   removed the Bark key" || echo "keychain:   no Bark key found"
else
  echo "keychain:   kept the Bark key (run with --remove-key to delete it)"
fi
echo "Done."
