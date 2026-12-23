#!/system/bin/sh
# Adapted from Spacewar BORE Profiles v1.0 by Willay24
# Usage: profile.sh [balance|performance|toggle|status]

CONF=/data/adb/h1nchek_bore
MODE_FILE=$CONF/mode
LOG=$CONF/apply.log
K=/proc/sys/kernel
VM=/proc/sys/vm
KGSL=/sys/class/kgsl/kgsl-3d0
CG=/dev/cpuctl

mkdir -p $CONF
current=$(cat $MODE_FILE 2>/dev/null)
[ -n "$current" ] || current=balance

write() {
	if [ ! -e "$1" ]; then
		echo "skip (missing): $1" >> $LOG
		return
	fi
	if echo "$2" 2>/dev/null > "$1"; then
		echo "ok: $1 = $(cat "$1" 2>/dev/null)" >> $LOG
	else
		echo "FAIL: $1 <- $2" >> $LOG
	fi
}

case "$1" in
balance|performance) mode=$1 ;;
toggle) [ "$current" = balance ] && mode=performance || mode=balance ;;
status) echo "$current"; exit 0 ;;
"") mode=$current ;;
*) echo "usage: $0 [balance|performance|toggle|status]"; exit 1 ;;
esac

if [ "$mode" = performance ]; then
	SLICE=2000000      PROTECT=1
	OFFSET=22          SCALE=1536
	RATE=500
	TOP_MIN=20         FG_MIN=0
	BG_MAX=60          SYSBG_MAX=80
	GPU_IDLE=120
	WB=500             STAT=1
else
	SLICE=4000000      PROTECT=2
	OFFSET=24          SCALE=1280
	RATE=4000
	TOP_MIN=0          FG_MIN=0
	BG_MAX=40          SYSBG_MAX=50
	GPU_IDLE=64
	WB=1500            STAT=10
fi

echo "== $mode $(date)" > $LOG

# BORE
if [ -e $K/sched_bore ]; then
	write $K/sched_bore 1
	write $K/sched_burst_inherit_type 2
	write $K/sched_burst_smoothness 1
	write $K/sched_burst_penalty_offset $OFFSET
	write $K/sched_burst_penalty_scale $SCALE
	write $K/sched_burst_cache_lifetime 75000000
	write $K/sched_burst_protect_slice_lv $PROTECT
	write $K/sched_credit_cap_us 16000
	# Rounded up to whole 3.33 ms ticks (HZ=300)
	write $K/sysctl_sched_min_base_slice $SLICE
else
	echo "BORE sysctls not found, scheduler section skipped" >> $LOG
fi

# schedutil, all clusters
for f in /sys/devices/system/cpu/cpufreq/policy*/schedutil/rate_limit_us \
	 /sys/devices/system/cpu/cpufreq/schedutil/rate_limit_us; do
	[ -e "$f" ] && write "$f" $RATE
done

# uclamp
write $CG/top-app/cpu.uclamp.min $TOP_MIN
write $CG/top-app/cpu.uclamp.latency_sensitive 1
write $CG/foreground/cpu.uclamp.min $FG_MIN
write $CG/background/cpu.uclamp.max $BG_MAX
write $CG/system-background/cpu.uclamp.max $SYSBG_MAX

# GPU
write $KGSL/idle_timer $GPU_IDLE
write $KGSL/force_clk_on 0
write $KGSL/force_bus_on 0
write $KGSL/force_rail_on 0
write $KGSL/bus_split 1

# VM housekeeping
write $VM/dirty_writeback_centisecs $WB
write $VM/stat_interval $STAT

echo $mode > $MODE_FILE
echo "Profile: $mode"
