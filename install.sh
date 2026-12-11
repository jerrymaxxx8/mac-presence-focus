#!/bin/sh
# Build the listener, store the Bark device key in the login keychain,
# and run the listener at login with a LaunchAgent.
#   ./install.sh              install or update
#   ./install.sh --reset-key  also replace the stored Bark key
set -eu

LABEL=local.office-focus-listener
SERVICE=local.office-focus-listener.bark
APP_DIR="$HOME/Library/Application Support/OfficeFocusListener"
BIN="$APP_DIR/office-focus-listener"
PLIST="$HOME/Library/LaunchAgents/$LABEL.plist"
ROOT="$(cd "$(dirname "$0")" && pwd)"
STAMP=$(date +%Y%m%d-%H%M%S)-$$
DOMAIN="gui/$(id -u)"

RESET_KEY=0
case "${1:-}" in
  "") ;;
  --reset-key) RESET_KEY=1 ;;
  *) echo "usage: $0 [--reset-key]" >&2; exit 2 ;;
esac

"$ROOT/build.sh"

# 1. Binary
mkdir -p "$APP_DIR"
chmod 700 "$APP_DIR"
CHANGED=0
if [ -f "$BIN" ] && cmp -s "$ROOT/build/office-focus-listener" "$BIN"; then
  echo "binary:     already up to date"
else
  [ -f "$BIN" ] && cp -p "$BIN" "$BIN.bak-$STAMP" && echo "backup:     $BIN.bak-$STAMP"
  cp "$ROOT/build/office-focus-listener" "$BIN"
  chmod 700 "$BIN"
  CHANGED=1
  echo "binary:     installed $BIN"
fi

# 2. Bark device key, stored by the listener itself so that it can read it later
has_key() { security find-generic-password -s "$SERVICE" -a device-key >/dev/null 2>&1; }
if [ "$RESET_KEY" -eq 1 ] && has_key; then
  security delete-generic-password -s "$SERVICE" -a device-key >/dev/null
  echo "keychain:   removed the old Bark key"
fi
if has_key; then
  echo "keychain:   Bark key already stored"
  if [ "$CHANGED" -eq 1 ]; then
    echo "note:       this build is new, so macOS may ask once whether office-focus-listener"
    echo "            may use the keychain item; choose Always Allow, or run ./install.sh --reset-key"
  fi
else
  printf 'Bark device key (the part after api.day.app/ in your Bark URL): '
  stty -echo 2>/dev/null || true
  IFS= read -r KEY
  stty echo 2>/dev/null || true
  echo
  case "$KEY" in
    ""|*[!A-Za-z0-9]*) echo "error: the key should contain only letters and digits" >&2; exit 1 ;;
  esac
  printf '%s' "$KEY" | "$BIN" --store-key 2>/dev/null || { echo "error: could not store the key in the keychain" >&2; exit 1; }
  KEY=""
  CHANGED=1
  echo "keychain:   stored the Bark key"
fi

# 3. LaunchAgent
mkdir -p "$(dirname "$PLIST")"
TMP="$PLIST.tmp-$$"
sed "s|__BINARY__|$BIN|" "$ROOT/launchd/$LABEL.plist" > "$TMP"
plutil -lint "$TMP" >/dev/null
if [ -f "$PLIST" ] && cmp -s "$TMP" "$PLIST"; then
  rm -f "$TMP"
  echo "launchd:    agent already configured"
else
  [ -f "$PLIST" ] && cp -p "$PLIST" "$PLIST.bak-$STAMP" && echo "backup:     $PLIST.bak-$STAMP"
  mv "$TMP" "$PLIST"
  chmod 600 "$PLIST"
  CHANGED=1
  echo "launchd:    wrote $PLIST"
fi

if launchctl print "$DOMAIN/$LABEL" >/dev/null 2>&1; then
  if [ "$CHANGED" -eq 1 ]; then
    launchctl bootout "$DOMAIN/$LABEL" 2>/dev/null || true
    launchctl bootstrap "$DOMAIN" "$PLIST"
    echo "launchd:    restarted $LABEL"
  else
    echo "launchd:    $LABEL is running, nothing changed"
  fi
else
  launchctl bootstrap "$DOMAIN" "$PLIST"
  echo "launchd:    started $LABEL"
fi
echo "Done. The listener now runs at every login."
