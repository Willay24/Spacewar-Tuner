#!/system/bin/sh
# Usage: apply.sh [restore]
MODDIR=${MODDIR:-$(dirname "$(readlink -f "$0")")}
. "$MODDIR/lib.sh"
. "$MODDIR/features.sh"

# one run at a time (boot, delayed re-apply and WebUI can overlap)
LOCK=$R/dev/h1nchek.lock
n=0
until mkdir "$LOCK" 2>/dev/null; do
  n=$((n+1)); [ $n -ge 15 ] && break; sleep 1
done
trap 'rmdir "$LOCK" 2>/dev/null' EXIT
: > "$LOG" 2>/dev/null

if [ "$1" = restore ]; then
  pid=$(cat "$R/dev/h1nchek_daemon.pid" 2>/dev/null)
  [ -n "$pid" ] && grep -q h1nchekd.sh "/proc/$pid/cmdline" 2>/dev/null && kill "$pid" && sleep 1
  [ -f "$VOL/palm_on" ] && { echo 0 > "$R/sys/class/ntouch/ntouch_dev/palm_sensor"; rm -f "$VOL/palm_on"; } 2>/dev/null
  restore_nodes mode
  for g in cpu thermal touch; do restore_nodes $g; done
  [ -f "$VOL/thermal_cap" ] && thermal_cap 100
  for g in anim doze usage; do restore_settings $g; done
  restore_props gpu; restore_props debug
  say "restored"
  exit 0
fi

load_config
for f in $FEATURES; do "f_$f"; done
[ "$HEAP_GROWTH_LIMIT" = 1 ] && say "note: heap limit option removed, it had no effect after boot"
[ "$HIDE_OEM_UNLOCK" = 1 ] && sh "$MODDIR/hide_oem.sh"
# the watcher exits by itself when nothing needs it, and ignores duplicate starts
if [ "$AUTO_MODE" = 1 ] || { [ "$MANAGE_TOUCH" = 1 ] && [ "$TOUCH_AUTO_GAME" = 1 ]; }; then
  nohup sh "$MODDIR/h1nchekd.sh" >/dev/null 2>&1 &
fi
say "profile=$PROFILE ok=$OK skipped=$SKIP failed=$FAIL"
