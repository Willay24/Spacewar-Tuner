#!/system/bin/sh
MODDIR=$(dirname "$(readlink -f "$0")")
. "$MODDIR/config.sh"

[ "$PROFILE" != "custom" ] && [ -f "$MODDIR/profiles/$PROFILE.sh" ] && . "$MODDIR/profiles/$PROFILE.sh"

prop_set() {
  [ "$(settings get global "$1" 2>/dev/null)" != "$2" ] && settings put global "$1" "$2"
}

is_managed() {
  for m in /data/adb/modules/*/; do
    [ "$m" = "$MODDIR/" ] && continue
    [ -f "${m}system.prop" ] && grep -q "$1" "${m}system.prop" 2>/dev/null && return 0
    [ -f "${m}service.sh" ] && grep -q "$1" "${m}service.sh" 2>/dev/null && return 0
  done
  return 1
}

# --- animations ---
if [ "$MANAGE_ANIM" = "1" ]; then
  CUR=$(settings get global window_animation_scale 2>/dev/null)
  if [ "$CUR" != "$ANIM_SCALE" ]; then
    prop_set window_animation_scale "$ANIM_SCALE"
    prop_set transition_animation_scale "$ANIM_SCALE"
    prop_set animator_duration_scale "$ANIM_SCALE"
  fi
fi

# --- doze ---
if [ "$MANAGE_DOZE" = "1" ]; then
  prop_set app_standby_enabled "$DOZE_ENABLED"
  if [ "$DOZE_AGGRESSIVE" = "1" ]; then
    prop_set device_idle_constants "light_after_inactive_to=30000,light_idle_to=60000,light_idle_factor=1.5,light_max_idle_to=300000"
  else
    settings delete global device_idle_constants 2>/dev/null
  fi
  prop_set adaptive_battery_management_enabled "$ADAPTIVE_BATTERY"
fi

# --- dns ---
if [ "$MANAGE_DNS" = "1" ] && ! is_managed "private_dns"; then
  prop_set private_dns_mode "$DNS_MODE"
  prop_set private_dns_specifier "$DNS_HOST"
fi

# --- network ---
if [ "$TCP_FASTOPEN" = "1" ]; then
  [ "$(cat /proc/sys/net/ipv4/tcp_fastopen 2>/dev/null)" != "3" ] && \
    sysctl -w net.ipv4.tcp_fastopen=3 2>/dev/null
fi
sysctl -w net.core.rmem_max=2097152 2>/dev/null
sysctl -w net.core.wmem_max=2097152 2>/dev/null

# wifi scan throttle
if [ "$WIFI_SCAN_THROTTLE" = "1" ]; then
  prop_set wifi_scan_throttle_enabled 1
fi

# --- cpu governor ---
if [ "$MANAGE_CPU" = "1" ] && ! is_managed "scaling_governor"; then
  for gov in /sys/devices/system/cpu/cpu[0-9]*/cpufreq/scaling_governor; do
    [ -w "$gov" ] && echo "$CPU_GOV" > "$gov" 2>/dev/null
  done
fi

# --- swappiness ---
if [ -w /proc/sys/vm/swappiness ]; then
  [ "$(cat /proc/sys/vm/swappiness)" != "$SWAPPINESS" ] && \
    echo "$SWAPPINESS" > /proc/sys/vm/swappiness 2>/dev/null
fi

# zram writeback (if supported by the kernel)
if [ "$ZRAM_WRITEBACK" = "1" ] && [ -w /sys/block/zram0/writeback ]; then
  echo idle > /sys/block/zram0/writeback 2>/dev/null
fi

# --- gpu renderer ---
if ! is_managed "debug.hwui.renderer"; then
  resetprop debug.hwui.renderer "$GPU_RENDERER" 2>/dev/null
fi

# --- debug props (use with caution) ---
if [ "$DEBUG_PROPS_OFF" = "1" ]; then
  resetprop ro.debuggable 0 2>/dev/null
  resetprop ro.secure 1 2>/dev/null
fi

# --- usage stats ---
prop_set usage_stats_enabled "$USAGE_STATS"

# --- thermal (custom addition) ---
# 0=default 1=performance 2=battery-saver — only if the kernel supports it
if [ "$THERMAL_MODE" != "0" ] && [ -f /sys/class/thermal/thermal_message/sconfig ]; then
  echo "$THERMAL_MODE" > /sys/class/thermal/thermal_message/sconfig 2>/dev/null
fi

# heap growth limit override (custom addition: raises the heap limit for apps)
if [ "$HEAP_GROWTH_LIMIT" = "1" ]; then
  resetprop dalvik.vm.heapgrowthlimit 256m 2>/dev/null
  resetprop dalvik.vm.heapmaxfree 8m 2>/dev/null
fi

# --- touch (nothing_touch kernel nodes) ---
# tuning values are stored first, the kernel pushes them to the IC while game mode is on
if [ "$MANAGE_TOUCH" = "1" ]; then
  NT=/sys/class/ntouch/ntouch_dev
  if [ -w "$NT/touch_mode" ]; then
    tnum() {
      case "$1" in ''|*[!0-9]*) echo "$4"; return ;; esac
      [ "$1" -lt "$2" ] && { echo "$2"; return; }
      [ "$1" -gt "$3" ] && { echo "$3"; return; }
      echo "$1"
    }
    echo "2 $(tnum "$TOUCH_SENSITIVITY" 0 4 2)" > "$NT/touch_mode" 2>/dev/null
    echo "3 $(tnum "$TOUCH_TOLERANCE" 0 4 2)" > "$NT/touch_mode" 2>/dev/null
    echo "7 $(tnum "$TOUCH_EDGE_FILTER" 0 3 0)" > "$NT/touch_mode" 2>/dev/null
    [ -w "$NT/palm_sensor" ] && echo "$(tnum "$TOUCH_PALM" 0 1 0)" > "$NT/palm_sensor" 2>/dev/null
    [ "$TOUCH_AUTO_GAME" != "1" ] && [ -w "$NT/game_mode" ] && echo "$(tnum "$TOUCH_GAME_MODE" 0 1 0)" > "$NT/game_mode" 2>/dev/null
    # per-app watcher: exits by itself when disabled, ignores duplicate starts
    [ "$TOUCH_AUTO_GAME" = "1" ] && nohup sh "$MODDIR/touchd.sh" >/dev/null 2>&1 &
  else
    echo "touch: nothing_touch nodes not found, skipped"
  fi
fi

# --- bore profile ---
case "$BORE_PROFILE" in
  balance|performance)
    if [ -e /proc/sys/kernel/sched_bore ]; then
      sh "$MODDIR/bore_profile.sh" "$BORE_PROFILE"
    else
      echo "BORE not detected, profile skipped"
    fi
    ;;
esac

# --- hide oem unlock prop (on unless set to 0) ---
[ "${HIDE_OEM_UNLOCK:-1}" = "1" ] && sh "$MODDIR/hide_oem.sh"

echo "OK"
