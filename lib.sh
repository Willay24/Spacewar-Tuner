#!/system/bin/sh
# Shared helpers. Caller sets MODDIR. H1_ROOT is only for testing off-device.
R=${H1_ROOT:-}
VOL=$R/dev/h1nchek_state          # kernel/prop originals: cleared by reboot
PERSIST=$R/data/adb/h1nchek_state # settings originals: survive reboot
LOG=$R/data/local/tmp/h1nchek.log
OK=0 SKIP=0 FAIL=0

KEYS=" PROFILE MANAGE_CPU CPU_GOV ZRAM_WRITEBACK HEAP_GROWTH_LIMIT GPU_RENDERER THERMAL_MODE MANAGE_ANIM ANIM_SCALE MANAGE_DOZE DOZE_ENABLED DOZE_AGGRESSIVE ADAPTIVE_BATTERY DEBUG_PROPS_OFF USAGE_STATS MANAGE_TOUCH TOUCH_GAME_MODE TOUCH_AUTO_GAME TOUCH_SENSITIVITY TOUCH_TOLERANCE TOUCH_EDGE_FILTER TOUCH_PALM HIDE_OEM_UNLOCK AUTO_MODE PERF_LEVEL BATTERY_CAP IDLE_CAP MAX_TEMP "

# Nothing Touch guard: every required node, live, plus a scan made on this kernel
NT_DIR=$R/sys/class/ntouch/ntouch_dev
nt_missing() {
  m=""
  for n in touch_mode game_mode palm_sensor; do [ -w "$NT_DIR/$n" ] || m="$m $n"; done
  for i in 2 3 7; do grep -q "^$i " "$NT_DIR/touch_mode" 2>/dev/null || m="$m mode$i"; done
  echo $m
}
nt_linked() { [ "$(cat "$MODDIR/nt_scan" 2>/dev/null)" = "$(uname -r)" ] && [ -z "$(nt_missing)" ]; }

# nt_thermal: cpu_limits caps each CPU cluster, sconfig records the selected mode
TM=${R}/sys/class/thermal/thermal_message
CPUDIR=${R}/sys/devices/system/cpu/cpufreq

# highest available frequency of policy DIR at or below PERCENT of its maximum
pct_freq() {
  top=$(cat "$1/cpuinfo_max_freq" 2>/dev/null) || return 1
  best=""
  for q in $(cat "$1/scaling_available_frequencies" 2>/dev/null); do
    [ "$q" -le $((top / 100 * $2)) ] && [ "$q" -gt "${best:-0}" ] && best=$q
  done
  [ "$2" -ge 100 ] && best=$top
  [ -n "$best" ] && echo "$best"
}

# thermal_cap PERCENT (100 releases the cap)
thermal_cap() {
  [ -w "$TM/cpu_limits" ] || return 1
  [ "$1" -ge 100 ] || { mkdir -p "$VOL" && echo "$1" > "$VOL/thermal_cap"; }
  for d in "$CPUDIR"/policy*; do
    v=$(pct_freq "$d" "$1") || continue
    { echo "cpu${d##*policy} $v" > "$TM/cpu_limits"; } 2>/dev/null || return 1
    now=$(cat "$d/scaling_max_freq" 2>/dev/null)
    [ "$1" -lt 100 ] && [ "${now:-0}" -gt "$v" ] && say "note: ${d##*/} asked for $v, kernel allows $now"
  done
  [ "$1" -lt 100 ] || rm -f "$VOL/thermal_cap"
  return 0
}

# Parse KEY=VALUE without executing the file
read_conf() {
  [ -f "$1" ] || return 0
  while IFS='=' read -r k val || [ -n "$k" ]; do
    val=${val%"$(printf '\r')"}
    case $k in ''|*[!A-Z_]*) continue ;; esac
    case "$KEYS" in *" $k "*) ;; *) continue ;; esac
    case $val in *[!A-Za-z0-9._-]*) say "bad value ignored: $k"; continue ;; esac
    eval "$k=\$val"
  done < "$1"
}

# defaults -> user config -> preset
load_config() {
  read_conf "$MODDIR/config.sh.default"
  read_conf "$MODDIR/config.sh"
  [ "$PROFILE" = custom ] || read_conf "$MODDIR/profiles/$PROFILE.sh"
}

say() { echo "$*"; echo "$(date '+%T') $*" >> "$LOG" 2>/dev/null; }
skip() { SKIP=$((SKIP+1)); say "skip: $*"; }
fail() { FAIL=$((FAIL+1)); say "FAIL: $*"; }

slot() { echo "$1" | tr '/ ' '__'; }

# set_node GROUP PATH VALUE : remember original, write, read back
set_node() {
  [ -e "$R$2" ] || { skip "$2 missing"; return 1; }
  s=$VOL/$1/$(slot "$2")
  if [ ! -f "$s" ]; then
    mkdir -p "$VOL/$1"
    printf '%s\n%s\n' "$2" "$(cat "$R$2" 2>/dev/null)" > "$s"
  fi
  if { echo "$3" > "$R$2"; } 2>/dev/null && [ "$(cat "$R$2" 2>/dev/null)" = "$3" ]; then
    OK=$((OK+1))
  else
    fail "$2 <- $3 (now: $(cat "$R$2" 2>/dev/null))"
  fi
}

restore_nodes() {
  for s in "$VOL/$1"/*; do
    [ -f "$s" ] || continue
    { read -r p; read -r old; } < "$s"
    [ -e "$R$p" ] && { echo "$old" > "$R$p"; } 2>/dev/null
    rm -f "$s"
  done
}

# put_setting GROUP KEY VALUE (Settings.Global)
put_setting() {
  s=$PERSIST/$1/$2
  if [ ! -f "$s" ]; then
    mkdir -p "$PERSIST/$1"
    printf '%s\n%s\n' "$2" "$(settings get global "$2" 2>/dev/null)" > "$s"
  fi
  settings put global "$2" "$3" >/dev/null 2>&1
  if [ "$(settings get global "$2" 2>/dev/null)" = "$3" ]; then OK=$((OK+1)); else fail "setting $2"; fi
}

restore_setting() {
  s=$PERSIST/$1/$2
  [ -f "$s" ] || return 0
  { read -r key; read -r old; } < "$s"
  if [ "$old" = null ] || [ -z "$old" ]; then
    settings delete global "$key" >/dev/null 2>&1 || return 1
  else
    settings put global "$key" "$old" >/dev/null 2>&1 || return 1
  fi
  rm -f "$s"
}

restore_settings() {
  for f in "$PERSIST/$1"/*; do [ -f "$f" ] && restore_setting "$1" "${f##*/}"; done
}

set_prop() {
  s=$VOL/prop_$1/$2
  if [ ! -f "$s" ]; then mkdir -p "$VOL/prop_$1"; getprop "$2" > "$s"; fi
  if resetprop "$2" "$3" 2>/dev/null; then OK=$((OK+1)); else fail "prop $2"; fi
}

restore_props() {
  for s in "$VOL/prop_$1"/*; do
    [ -f "$s" ] || continue
    old=$(cat "$s")
    if [ -n "$old" ]; then resetprop "${s##*/}" "$old"; else resetprop --delete "${s##*/}"; fi
    rm -f "$s"
  done
}

# clamp VALUE MIN MAX FALLBACK
clamp() {
  case $1 in ''|*[!0-9]*) echo "$4"; return ;; esac
  if [ "$1" -lt "$2" ] || [ "$1" -gt "$3" ]; then echo "$4"; else echo "$1"; fi
}
