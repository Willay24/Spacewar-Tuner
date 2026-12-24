#!/system/bin/sh
# Runs early in boot, before `settings` works, so finish in the background.
touch /data/local/tmp/touchguard_disable
sh "${0%/*}/touchguard/uninstall.sh"
rm -f /data/local/tmp/touchguard_disable /data/local/tmp/touchguard*.pid

(
  until [ "$(getprop sys.boot_completed)" = 1 ]; do sleep 2; done
  sleep 5
  for s in /data/adb/h1nchek_state/*/*; do
    [ -f "$s" ] || continue
    { read -r key; read -r old; } < "$s"
    if [ "$old" = null ] || [ -z "$old" ]; then
      settings delete global "$key"
    else
      settings put global "$key" "$old"
    fi
  done
  rm -rf /data/adb/h1nchek_state
  rm -f /data/local/tmp/h1nchek_oem.log /data/local/tmp/h1nchek.log
) >/dev/null 2>&1 &
