#!/system/bin/sh
# Per-app game mode: turns nothing_touch game_mode on while a listed app is in top-app.
MODDIR=${MODDIR:-$(dirname "$(readlink -f "$0")")}
NT=${NT:-/sys/class/ntouch/ntouch_dev}
TOPAPP=${TOPAPP:-/dev/cpuset/top-app/cgroup.procs}
PROC=${PROC:-/proc}
PIDFILE=${PIDFILE:-/dev/h1nchek_touchd.pid}
GAMES="$MODDIR/games.txt"

# single instance
old=$(cat "$PIDFILE" 2>/dev/null)
[ -n "$old" ] && grep -q touchd.sh "/proc/$old/cmdline" 2>/dev/null && exit 0
echo $$ > "$PIDFILE"

load_config() {
  . "$MODDIR/config.sh"
  [ "$PROFILE" != "custom" ] && [ -f "$MODDIR/profiles/$PROFILE.sh" ] && . "$MODDIR/profiles/$PROFILE.sh"
}

num() { # value min max fallback
  case "$1" in ''|*[!0-9]*) echo "$4"; return ;; esac
  if [ "$1" -lt "$2" ] || [ "$1" -gt "$3" ]; then echo "$4"; else echo "$1"; fi
}

# sets PKG SENS TOL EDGE for the first listed app found in top-app
find_game() {
  PKG=""
  [ -f "$GAMES" ] || return 1
  for pid in $(cat "$TOPAPP" 2>/dev/null); do
    name=$(tr '\0' '\n' < "$PROC/$pid/cmdline" 2>/dev/null | head -n 1)
    name=${name%%:*}
    [ -n "$name" ] || continue
    while read -r p s t e _ || [ -n "$p" ]; do
      [ "$p" = "$name" ] || continue
      PKG=$p; SENS=$s; TOL=$t; EDGE=$e
      return 0
    done < "$GAMES"
  done
  return 1
}

mode_val() { awk -v m="$1" '$1==m{print $2}' "$NT/touch_mode"; }

last=""
while true; do
  [ -f "$MODDIR/disable" ] || [ -f "$MODDIR/remove" ] && break
  load_config
  [ "$MANAGE_TOUCH" = "1" ] && [ "$TOUCH_AUTO_GAME" = "1" ] || break

  want=0; SENS=""; TOL=""; EDGE=""
  find_game && want=1
  [ "$TOUCH_GAME_MODE" = "1" ] && want=1   # manual "always on" still wins

  s=$(num "$SENS" 0 4 "$(num "$TOUCH_SENSITIVITY" 0 4 2)")
  t=$(num "$TOL"  0 4 "$(num "$TOUCH_TOLERANCE" 0 4 2)")
  e=$(num "$EDGE" 0 3 "$(num "$TOUCH_EDGE_FILTER" 0 3 0)")

  # compare with what the kernel reports, so failed or overwritten writes are retried
  if [ "$(cat "$NT/game_mode")" != "$want" ] || { [ "$want" = "1" ] &&
       [ "$(mode_val 2) $(mode_val 3) $(mode_val 7)" != "$s $t $e" ]; }; then
    echo "2 $s" > "$NT/touch_mode"
    echo "3 $t" > "$NT/touch_mode"
    echo "7 $e" > "$NT/touch_mode"
    echo "$want" > "$NT/game_mode"
    msg="game_mode=$want app=${PKG:-none} sens=$s tol=$t edge=$e"
    [ "$msg" != "$last" ] && log -t h1nchek_touchd "$msg" 2>/dev/null
    last=$msg
  fi
  [ -n "$ONCE" ] && break
  sleep 2
done

# leaving auto mode: hand game_mode back to the manual toggle
[ -n "$ONCE" ] || { num "$TOUCH_GAME_MODE" 0 1 0 > "$NT/game_mode"; rm -f "$PIDFILE"; }
