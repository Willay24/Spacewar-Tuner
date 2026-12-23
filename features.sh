#!/system/bin/sh
# One function per feature. Each one either applies or restores, never "does nothing".

f_anim() {
  [ "$MANAGE_ANIM" = 1 ] || { restore_settings anim; return; }
  for k in window_animation_scale transition_animation_scale animator_duration_scale; do
    put_setting anim "$k" "$ANIM_SCALE"
  done
}

f_doze() {
  [ "$MANAGE_DOZE" = 1 ] || { restore_settings doze; return; }
  put_setting doze app_standby_enabled "$DOZE_ENABLED"
  put_setting doze adaptive_battery_management_enabled "$ADAPTIVE_BATTERY"
  if [ "$DOZE_AGGRESSIVE" = 1 ]; then
    put_setting doze device_idle_constants "light_after_inactive_to=30000,light_idle_to=60000,light_idle_factor=1.5,light_max_idle_to=300000"
  else
    restore_setting doze device_idle_constants
  fi
}

f_usage() {
  if [ "$USAGE_STATS" = 1 ]; then restore_settings usage; else put_setting usage usage_stats_enabled 0; fi
}

f_cpu() {
  [ "$MANAGE_CPU" = 1 ] || { restore_nodes cpu; return; }
  for d in "$R"/sys/devices/system/cpu/cpufreq/policy*; do
    [ -d "$d" ] || continue
    d=${d#"$R"}
    case " $(cat "$R$d/scaling_available_governors" 2>/dev/null) " in
      *" $CPU_GOV "*) set_node cpu "$d/scaling_governor" "$CPU_GOV" ;;
      *) skip "governor $CPU_GOV not available on ${d##*/}" ;;
    esac
  done
}

f_memory() {
  # one-shot action, nothing to restore
  if [ "$ZRAM_WRITEBACK" = 1 ]; then
    { echo idle > "$R/sys/block/zram0/writeback"; } 2>/dev/null || skip "zram writeback not set up"
  fi
}

f_gpu() {
  case $GPU_RENDERER in
    skiagl|skiavk) set_prop gpu debug.hwui.renderer "$GPU_RENDERER" ;;
    *) restore_props gpu; skip "renderer '$GPU_RENDERER' is not supported by HWUI" ;;
  esac
}

f_debug() {
  [ "$DEBUG_PROPS_OFF" = 1 ] || { restore_props debug; return; }
  set_prop debug ro.debuggable 0
  set_prop debug ro.secure 1
}

f_thermal() {
  case $THERMAL_MODE in
    1|2) set_node thermal /sys/class/thermal/thermal_message/sconfig "$THERMAL_MODE" ;;
    *) restore_nodes thermal ;;
  esac
}

f_touch() {
  NT=/sys/class/ntouch/ntouch_dev
  if [ "$MANAGE_TOUCH" != 1 ]; then restore_nodes touch; return; fi
  [ -w "$R$NT/touch_mode" ] || { skip "nothing_touch nodes not found"; return; }
  # touch_mode reads back a table, so it can't use set_node
  { echo "2 $(clamp "$TOUCH_SENSITIVITY" 0 4 2)" > "$R$NT/touch_mode"
    echo "3 $(clamp "$TOUCH_TOLERANCE" 0 4 2)" > "$R$NT/touch_mode"
    echo "7 $(clamp "$TOUCH_EDGE_FILTER" 0 3 0)" > "$R$NT/touch_mode"; } 2>/dev/null || fail touch_mode
  set_node touch $NT/palm_sensor "$(clamp "$TOUCH_PALM" 0 1 0)"
  if [ "$TOUCH_AUTO_GAME" = 1 ]; then
    nohup sh "$MODDIR/touchd.sh" >/dev/null 2>&1 &
  else
    set_node touch $NT/game_mode "$(clamp "$TOUCH_GAME_MODE" 0 1 0)"
  fi
}

FEATURES="anim doze usage cpu memory gpu debug thermal touch"
