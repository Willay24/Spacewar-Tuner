SKIPUNZIP=0
ui_print "- Spacewar-Tuner v8.0"
ui_print "- Device: $(getprop ro.product.model)"
ui_print "- Android: $(getprop ro.build.version.release) (SDK $(getprop ro.build.version.sdk))"
ui_print "- ABI: $ARCH"

API=$(getprop ro.build.version.sdk)
[ "$API" -lt 26 ] && ui_print "! Android < 8.0, some tweaks may not work"

set_perm_recursive $MODPATH 0 0 0755 0644
set_perm $MODPATH/service.sh       0 0 0755
set_perm $MODPATH/post-fs-data.sh  0 0 0755
set_perm $MODPATH/apply.sh         0 0 0755
set_perm $MODPATH/actions.sh       0 0 0755
set_perm $MODPATH/cpu_detect.sh    0 0 0755
set_perm $MODPATH/h1nchekd.sh        0 0 0755
set_perm $MODPATH/hide_oem.sh      0 0 0755
set_perm $MODPATH/action.sh        0 0 0755
set_perm $MODPATH/uninstall.sh     0 0 0755

if [ "$IS64BIT" = "true" ]; then
  rm -f "$MODPATH/system/bin/busybox_arm"
  set_perm "$MODPATH/system/bin/busybox_arm64" 0 2000 0755
  ui_print "- busybox: arm64"
else
  rm -f "$MODPATH/system/bin/busybox_arm64"
  set_perm "$MODPATH/system/bin/busybox_arm" 0 2000 0755
  ui_print "- busybox: arm"
fi

for d in /data/adb/modules /data/adb/ap/modules /data/adb/ksu/modules; do
  for id in Spacewar-Tuner h1nchek_tweaks; do
    [ -f "$d/$id/config.sh" ] || continue
    cp -f "$d/$id/config.sh" "$MODPATH/config.sh" 2>/dev/null
    [ -f "$d/$id/games.txt" ] && cp -f "$d/$id/games.txt" "$MODPATH/games.txt"
    ui_print "- config.sh preserved from previous version"
    break 2
  done
done

# Remove the module installed under the old ID. Its uninstall.sh is deleted
# first, because it would wipe the saved state that this module still uses.
for d in /data/adb/modules /data/adb/ap/modules /data/adb/ksu/modules; do
  [ -d "$d/h1nchek_tweaks" ] || continue
  rm -f "$d/h1nchek_tweaks/uninstall.sh"
  touch "$d/h1nchek_tweaks/remove"
  ui_print "- Old h1nchek_tweaks module will be removed on reboot"
done

( MODPATH="$MODPATH/touchguard"; . "$MODPATH/setup.sh" )
# two filters cannot share one touchscreen
if [ -d /data/adb/modules/touchguard ]; then
  touch /data/adb/modules/touchguard/remove
  ui_print "- Standalone TouchGuard will be removed on reboot"
fi

ui_print "- Bootloop protection: module auto-disables if boot fails"
ui_print "- Done, reboot required"
