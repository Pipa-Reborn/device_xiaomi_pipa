#!/system/bin/sh
#
# SPDX-License-Identifier: Apache-2.0
#
# Eng builds only: logs and adb for boots that hang at the boot animation.
#
# The boot animation starts before /data is mounted, and adbd comes from an
# APEX that is only there after it. So this starts right after /metadata is
# mounted and keeps the logs there, where recovery can read them. What is
# written to /data is rolled back when a new slot does not finish booting.

G=/config/usb_gadget/g1
C=$G/configs/b.1
D=/metadata/bootlog
T=/dev/bootlog

booted() { [ "$(getprop sys.boot_completed)" = 1 ]; }

has_adb() { ls -l $C 2>/dev/null | grep -q ffs.adb && [ -n "$(cat $G/UDC 2>/dev/null)" ]; }

# The gadget is normally bound by system_server, do not wait for it
bind_adb() {
    has_adb && return
    [ -d $G/functions/ffs.adb ] && [ -d $C ] || return
    grep -q ' /dev/usb-ffs/adb ' /proc/mounts || return
    udc=$(ls /sys/class/udc 2>/dev/null | head -n 1)
    [ -n "$udc" ] || return
    [ "$(getprop init.svc.adbd)" = running ] || setprop ctl.start adbd
    n=0
    while [ "$(getprop sys.usb.ffs.ready)" != 1 ] && [ $n -lt 10 ]; do sleep 1; n=$((n + 1)); done
    has_adb && return
    [ -n "$(cat $G/UDC)" ] && echo none > $G/UDC
    for l in $C/*; do [ -L "$l" ] && rm "$l"; done
    echo 0x18d1 > $G/idVendor
    echo 0x4ee7 > $G/idProduct
    # The name the gadget HAL uses, so that it removes the link when it takes over
    ln -s $G/functions/ffs.adb $C/function0
    echo "$udc" > $G/UDC
    echo "bootlog: adb bound to $udc: $(cat $G/UDC)" > /dev/kmsg
}

# Where the services that open /data are waiting
stacks() {
    for name in init vold vdc keystore2 keymaster gatekeeper qseecomd servicemanager apexd modprobe f2fs; do
        for p in $(pgrep -f $name); do
            echo "== $p $(tr '\0' ' ' < /proc/$p/cmdline)"
            for t in /proc/$p/task/*; do
                echo "-- ${t##*/} $(cat $t/comm) $(cat $t/wchan)"
                cat $t/stack
            done
        done
    done
}

free_kb() { df -k /metadata | tail -n 1 | awk '{print $4}'; }

# A crash leaves nothing for save() to collect, so write out the kernel log
# as it comes. Two files of 1 MB at most.
follow() {
    n=0
    while ! booted && [ $n -lt 1200 ] && [ "$(free_kb)" -gt 8192 ]; do
        dmesg -c > $T/new
        if [ -s $T/new ]; then
            cat $T/new >> $D/kmsg.txt
            sync $D/kmsg.txt
            [ "$(stat -c %s $D/kmsg.txt)" -gt 1048576 ] && mv $D/kmsg.txt $D/kmsg-old.txt
        fi
        sleep 0.5
        n=$((n + 1))
    done
}

save() {
    mkdir -p $T $D
    timeout 10 logcat -d -b all -t 15000 2>/dev/null | gzip > $T/logcat-$1.gz
    {
        uname -a; uptime; getprop; cat /proc/mounts; cat /proc/modules
        ls -l /dev/qseecom /dev/smcinvoke /dev/0:0:0:49476 /dev/dma_heap /sys/class/udc $C
        ps -AT -o PID,TID,PPID,STAT,WCHAN,NAME,CMD
        stacks
        for f in state transactions failed_transaction_log; do echo "== binder $f"; cat /dev/binderfs/binder_logs/$f; done
    } 2>&1 | gzip > $T/state-$1.gz
    # /metadata is small and in use by vold and the updater, leave it room
    size=$(du -sk $T | cut -f1)
    if [ "$size" -lt 4096 ] && [ "$(free_kb)" -gt 8192 ]; then
        cp $T/*.gz $D/
    fi
    echo "bootlog: $1 s, $size KB, $(free_kb) KB free" >> $D/log.txt
    sync
}

grep -q ' /metadata ' /proc/mounts || exit 0
# Keep what the boot before this one left, it may have been the one that crashed
rm -rf $D-old
[ -d $D ] && mv $D $D-old
mkdir -p $T $D
for f in /sys/fs/pstore/*; do
    [ -f "$f" ] && gzip -c "$f" > $D/pstore-${f##*/}.gz
done
echo "bootlog: started at $(cat /proc/uptime)" > $D/log.txt
sync
follow &

# setprop waits for init, so a stuck init must only hold up this part
while ! booted; do
    if [ "$(getprop ro.persistent_properties.ready)" = true ]; then
        [ -n "$usb" ] || setprop persist.sys.usb.config adb
        usb=1
        bind_adb
    fi
    sleep 5
done &

s=0
while [ $s -lt 600 ] && ! booted; do
    # Blocked tasks with their stacks, follow() writes them out
    case $s in 25|60|180) echo w > /proc/sysrq-trigger ;; esac
    case $s in 10|30|90|180|420) save $s ;; esac
    sleep 5
    s=$((s + 5))
done
save end
