#!/system/bin/sh
# One watcher for automatic modes (performance/balanced/battery/idle) and per-app touch.
# It owns only CPU min/max frequency and ntouch nodes, never the governor.
MODDIR=${MODDIR:-$(dirname "$(readlink -f "$0")")}
. "$MODDIR/lib.sh"
LOG=$R/data/local/tmp/h1nchekd.log
PIDFILE=$R/dev/h1nchek_daemon.pid
NT=$R/sys/class/ntouch/ntouch_dev
CPUFREQ=/sys/devices/system/cpu/cpufreq
GAMES=$MODDIR/games.txt

old=$(cat "$PIDFILE" 2>/dev/null)
[ -n "$old" ] && grep -q h1nchekd.sh "/proc/$old/cmdline" 2>/dev/null && exit 0
echo $$ > "$PIDFILE"

screen_on() {
  for f in "$R"/sys/class/backlight/*/brightness; do
    [ -r "$f" ] && { [ "$(cat "$f")" != 0 ]; return; }
  done
  dumpsys power 2>/dev/null | grep -q 'mWakefulness=Awake'
}

# games.txt: package sens tol edge [mode]
find_app() {
  APP="" SENS="" TOL="" EDGE="" AMODE=""
  [ -f "$GAMES" ] || return
  for pid in $(cat "$R/dev/cpuset/top-app/cgroup.procs" 2>/dev/null); do
    name=$(tr '\0' '\n' < "$R/proc/$pid/cmdline" 2>/dev/null | head -n 1)
    name=${name%%:*}
    [ -n "$name" ] || continue
    while read -r p s t e m _ || [ -n "$p" ]; do
      [ "$p" = "$name" ] || continue
      APP=$p SENS=$s TOL=$t EDGE=$e AMODE=${m:-performance}
      return
    done < "$GAMES"
  done
}

# pause performance at MAX_TEMP, resume 3 degrees lower
too_hot() {
  t=$(cat "$R/sys/class/power_supply/battery/temp" 2>/dev/null)
  max=$(clamp "$MAX_TEMP" 35 48 43)
  case $t in ''|*[!0-9]*) return 1 ;; esac
  if [ "$t" -ge $((max * 10)) ]; then touch "$VOL/hot"
  elif [ "$t" -le $(((max - 3) * 10)) ]; then rm -f "$VOL/hot"
  fi
  [ -f "$VOL/hot" ]
}

# highest available frequency at or below PERCENT of the hardware maximum
freq_at() {
  top=$(cat "$R$1/cpuinfo_max_freq" 2>/dev/null) || return 1
  want=$((top / 100 * $2)) best=""
  for f in $(cat "$R$1/scaling_available_frequencies" 2>/dev/null); do
    [ "$f" -le "$want" ] && [ "$f" -gt "${best:-0}" ] && best=$f
  done
  [ -n "$best" ] && echo "$best"
}

# (re)write only what differs, so a power service that resets it gets corrected
cpu_target() { # file percent
  for d in "$R"$CPUFREQ/policy*; do
    d=${d#"$R"}
    v=$(freq_at "$d" "$2") || continue
    cur=$(cat "$R$d/$1" 2>/dev/null)
    if [ "$1" = scaling_max_freq ] && [ -f "$VOL/thermal_cap" ]; then
      s=$VOL/mode/$(slot "$d/$1")
      [ -f "$s" ] || { mkdir -p "$VOL/mode"; printf '%s\n%s\n' "$d/$1" "$(cat "$R$d/cpuinfo_max_freq")" > "$s"; }
      # already capped lower than this mode asks for
      [ "${cur:-0}" -le "$v" ] && continue
    fi
    [ "$cur" = "$v" ] || set_node mode "$d/$1" "$v"
  done
}

enforce() {
  case $1 in
    performance) cpu_target scaling_min_freq "$(clamp "$PERF_LEVEL" 30 80 50)" ;;
    battery)     cpu_target scaling_max_freq "$(clamp "$BATTERY_CAP" 50 100 70)" ;;
    idle)        cpu_target scaling_max_freq "$(clamp "$IDLE_CAP" 40 100 60)" ;;
  esac
}

touch_apply() { # game_mode(0/1), force(0/1)
  [ "$MANAGE_TOUCH" = 1 ] && nt_linked || return
  s=$(clamp "$SENS" 0 4 "$(clamp "$TOUCH_SENSITIVITY" 0 4 2)")
  t=$(clamp "$TOL" 0 4 "$(clamp "$TOUCH_TOLERANCE" 0 4 2)")
  e=$(clamp "$EDGE" 0 3 "$(clamp "$TOUCH_EDGE_FILTER" 0 3 0)")
  now=$(awk '$1==2{s=$2}$1==3{t=$2}$1==7{e=$2}END{print s" "t" "e}' "$NT/touch_mode" 2>/dev/null)
  [ "$2" = 0 ] && [ "$(cat "$NT/game_mode")" = "$1" ] && [ "$now" = "$s $t $e" ] && return
  # after screen-off the touch chip may have reset: toggle so the kernel pushes values again
  [ "$2" = 1 ] && echo 0 > "$NT/game_mode"
  echo "2 $s" > "$NT/touch_mode"
  echo "3 $t" > "$NT/touch_mode"
  echo "7 $e" > "$NT/touch_mode"
  echo "$1" > "$NT/game_mode"
}

leave() {
  restore_nodes mode
  nt_linked && clamp "$TOUCH_GAME_MODE" 0 1 0 > "$NT/game_mode"
  rm -f "$PIDFILE" "$VOL/mode_now" "$VOL/hot" "$VOL/was_off"
}

mkdir -p "$VOL"
trap 'leave; exit 0' TERM INT
while true; do
  [ -f "$MODDIR/disable" ] || [ -f "$MODDIR/remove" ] && break
  load_config
  [ "$AUTO_MODE" = 1 ] || { [ "$MANAGE_TOUCH" = 1 ] && [ "$TOUCH_AUTO_GAME" = 1 ]; } || break

  force=0 wait=3 APP="" SENS="" TOL="" EDGE="" AMODE=""
  if screen_on; then
    [ -f "$VOL/was_off" ] && { force=1; rm -f "$VOL/was_off"; }
    find_app
    case $PROFILE in gaming) mode=performance ;; battery) mode=battery ;; *) mode=balanced ;; esac
    case $AMODE in performance|balanced|battery) mode=$AMODE ;; esac
    [ "$mode" = performance ] && too_hot && mode=balanced
  else
    mode=idle wait=10
    touch "$VOL/was_off"
  fi

  [ "$AUTO_MODE" = 1 ] || mode=off
  if [ "$(cat "$VOL/mode_now" 2>/dev/null)" != "$mode" ]; then
    : > "$LOG"
    restore_nodes mode
    echo "$mode" > "$VOL/mode_now"
    say "mode=$mode app=${APP:-none}" >/dev/null
  fi
  enforce "$mode" >/dev/null

  # game mode is always off while the screen is off
  game=0
  if [ ! -f "$VOL/was_off" ]; then
    [ "$TOUCH_AUTO_GAME" = 1 ] && [ -n "$APP" ] && game=1
    [ "$TOUCH_GAME_MODE" = 1 ] && game=1
  fi
  touch_apply $game $force

  [ -n "$ONCE" ] && exit 0
  sleep $wait & wait $!
done
leave
