#!/bin/sh

PROG=`basename $0`

#DEV=`find /sys/devices/platform/sduh-ehci -name sd?`
DEV=`find /sys/devices/platform/sduh-?hci -name sd?`
if [ -z "$DEV" ]; then
	echo -e "There is no USB stick plugged in USB 2.0 port.\n"
	exit 1
fi

DEV_SUB=`basename $DEV`
if [ -z "`fdisk -l|grep ^Disk|grep \/dev\/$DEV_SUB`" ]; then
	echo -e "There is no USB stick plugged in USB 2.0 port.\n"
	exit 1
fi

df | grep ^\/dev\/$DEV_SUB | awk '{print "USB 2.0 port: USB stick "$1" is mounted to "$6;}'
USB20_MNT="`df | grep ^\/dev\/$DEV_SUB | awk '{ print $6 }'`"

TESTFILE_POSTFIX="/USB_20"
TESTFILE=$USB20_MNT$TESTFILE_POSTFIX
echo "USB_20_TEST_SUCCESS" > "$TESTFILE"

returncode=$?

if [ "$returncode" -ne "0" ];then
    echo "USB2.0 write FAIL "
    exit 1
fi

cat "$TESTFILE"
rm "$TESTFILE"
sync

echo
