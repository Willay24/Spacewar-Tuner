#!/system/bin/sh
# Manager "Action" button: re-check and remove again
MODDIR=$(dirname "$(readlink -f "$0")")
. "$MODDIR/lib.sh"
load_config
if [ "${HIDE_OEM_UNLOCK:-1}" = "1" ]; then
  sh "$MODDIR/hide_oem.sh"
else
  echo "Hide OEM unlock is turned off in the web UI"
fi
