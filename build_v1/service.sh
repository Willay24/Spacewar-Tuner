#!/system/bin/sh
until [ "$(getprop sys.boot_completed)" = "1" ]; do sleep 1; done
MODDIR=$(dirname "$(readlink -f "$0")")
settings put global window_animation_scale 0.5
settings put global transition_animation_scale 0.5
settings put global animator_duration_scale 0.5
settings put global app_standby_enabled 1
settings put global adaptive_battery_management_enabled 1
settings put global usage_stats_enabled 0
