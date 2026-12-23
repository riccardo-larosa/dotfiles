#!/usr/bin/env bash
# Install, remove, or check the local.ac-keep-awake LaunchDaemon.
# On AC power it sets pmset disablesleep=1 (stays awake with lid closed).
# On battery it sets pmset disablesleep=0 (sleeps normally).
set -euo pipefail

DIR="$(cd "$(dirname "$0")/ac-keep-awake" && pwd)"
SRC_SCRIPT="$DIR/ac-keep-awake.sh"
SRC_PLIST="$DIR/local.ac-keep-awake.plist"
DST_SCRIPT="/usr/local/libexec/ac-keep-awake.sh"
DST_PLIST="/Library/LaunchDaemons/local.ac-keep-awake.plist"
LABEL="local.ac-keep-awake"

require_root() {
  if [ "$(id -u)" -ne 0 ]; then
    echo "Run with sudo: sudo $0 $1" >&2
    exit 1
  fi
}

cmd_install() {
  require_root install
  install -d -m 755 /usr/local/libexec
  install -m 755 -o root -g wheel "$SRC_SCRIPT" "$DST_SCRIPT"
  install -m 644 -o root -g wheel "$SRC_PLIST" "$DST_PLIST"
  launchctl bootout "system/$LABEL" 2>/dev/null || true
  launchctl bootstrap system "$DST_PLIST"
  launchctl kickstart -k "system/$LABEL"
  echo "Installed $LABEL."
}

cmd_uninstall() {
  require_root uninstall
  launchctl bootout "system/$LABEL" 2>/dev/null || true
  rm -f "$DST_PLIST" "$DST_SCRIPT"
  /usr/bin/pmset -a disablesleep 0
  echo "Removed $LABEL and set disablesleep=0."
}

cmd_check() {
  if [ ! -f "$DST_PLIST" ] && [ ! -f "$DST_SCRIPT" ]; then
    echo "ok not installed (optional, for charger-bound laptops)"
    return 0
  fi

  if [ -x "$DST_SCRIPT" ]; then
    if cmp -s "$SRC_SCRIPT" "$DST_SCRIPT"; then
      echo "ok $DST_SCRIPT matches repo"
    else
      echo "warn $DST_SCRIPT differs from repo (run: sudo setup/ac-keep-awake.sh install)"
    fi
  else
    echo "fail $DST_SCRIPT missing or not executable"
  fi

  if [ -f "$DST_PLIST" ]; then
    if cmp -s "$SRC_PLIST" "$DST_PLIST"; then
      echo "ok $DST_PLIST matches repo"
    else
      echo "warn $DST_PLIST differs from repo (run: sudo setup/ac-keep-awake.sh install)"
    fi
  else
    echo "fail $DST_PLIST missing"
  fi

  if launchctl print "system/$LABEL" >/dev/null 2>&1; then
    echo "ok system/$LABEL loaded"
  else
    echo "warn system/$LABEL not loaded (run: sudo setup/ac-keep-awake.sh install)"
  fi
}

case "${1:-}" in
  install)   cmd_install ;;
  uninstall) cmd_uninstall ;;
  check)     cmd_check ;;
  *)
    echo "Usage: $0 {install|uninstall|check}" >&2
    exit 2
    ;;
esac
