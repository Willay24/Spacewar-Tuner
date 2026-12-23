#!/system/bin/sh
# Removes sys.oem_unlock_allowed (Android 16+). Based on the HideOEMUnlock module.
MODDIR=${MODDIR:-$(dirname "$(readlink -f "$0")")}
PROP=sys.oem_unlock_allowed
LOGFILE=${LOGFILE:-/data/local/tmp/h1nchek_oem.log}

API=$(getprop ro.build.version.sdk)
if [ "${API:-0}" -lt 36 ]; then
  echo "oem: Android 16+ only, skipped"
  exit 0
fi
command -v resetprop >/dev/null 2>&1 || { echo "oem: resetprop not found"; exit 2; }

[ -n "$(getprop $PROP)" ] && resetprop --delete $PROP 2>/dev/null

if [ -z "$(getprop $PROP)" ]; then
  status="✅ Removed"; rc=0
else
  status="⚠️ Not removed"; rc=1
fi
echo "oem: $status"
echo "$(date '+%F %T') $PROP $status" >> "$LOGFILE" 2>/dev/null
# show the result in the manager, keeping the module's own description
sed -i "s/^\(description=[^|]*[^| ]\).*/\1 | OEM prop: $status/" "$MODDIR/module.prop" 2>/dev/null
exit $rc
