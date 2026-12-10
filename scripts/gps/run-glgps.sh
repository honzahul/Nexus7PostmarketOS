#!/bin/sh
# Runs the proprietary Broadcom glgps (from Android 4.4.4 KTU84P for the Nexus 7 3G "tilapia")
# in the chroot /opt/android-gps. NMEA goes to the FIFO /opt/android-gps/data/gps/nmea_out,
# which gpsd reads.
R=/opt/android-gps

mountpoint -q $R/dev  || mount --bind /dev $R/dev
mountpoint -q $R/proc || mount -t proc proc $R/proc
mountpoint -q $R/sys  || mount --bind /sys $R/sys

# GPIO 162 = PU2 = nSTANDBY of the BCM4751 (glgps toggles it itself)
[ -d /sys/class/gpio/gpio162 ] || echo 162 > /sys/class/gpio/export
echo out > /sys/class/gpio/gpio162/direction
echo 0 > /sys/class/gpio/gpio162/value

mkdir -p $R/data/gps/log
[ -p $R/data/gps/nmea_out ] || { rm -f $R/data/gps/nmea_out; mkfifo -m 0644 $R/data/gps/nmea_out; }

# Android 4.4 libc needs a system property area, otherwise glgps crashes (SIGSEGV).
# An empty one is enough - create it with make-properties.py.
exec 9<$R/properties
export ANDROID_PROPERTY_WORKSPACE=9,131072
exec chroot $R /system/bin/glgps -c /system/etc/gps/gpsconfig-mainline.xml Periodic
