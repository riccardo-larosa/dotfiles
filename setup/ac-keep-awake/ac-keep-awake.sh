#!/bin/sh
# Toggle macOS disablesleep based on AC vs battery power.
# AC power sets SleepDisabled=1 so the Mac stays awake with the lid closed.
# Battery power sets SleepDisabled=0 so the Mac sleeps normally.
set -eu

ps_out=$(/usr/bin/pmset -g ps 2>/dev/null || true)
cur=$(/usr/bin/pmset -g 2>/dev/null | /usr/bin/awk '/SleepDisabled/ {print $2; exit}')

case "$ps_out" in
  *"'AC Power'"*)
    [ "$cur" = "1" ] || /usr/bin/pmset -a disablesleep 1
    ;;
  *"'Battery Power'"*)
    [ "$cur" = "0" ] || /usr/bin/pmset -a disablesleep 0
    ;;
esac
