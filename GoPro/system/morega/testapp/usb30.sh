#!/bin/sh

PROG=`basename $0`

DEV=`find /sys/devices/platform/xhci-hcd -name sd?`
if [ -z "$DEV" ]; then
	echo -e "There is no USB stick plugged in USB 3.0 port.\n"
	exit 1
fi

DEV_SUB=`basename $DEV`
if [ -z "`fdisk -l|grep ^Disk|grep \/dev\/$DEV_SUB`" ]; then
	echo -e "There is no USB stick plugged in USB 3.0 port.\n"
	exit 1
fi

df | grep ^\/dev\/$DEV_SUB | awk '{print "USB 3.0 port: USB stick "$1" is mounted to "$6;}'
USB30_MNT="`df | grep ^\/dev\/$DEV_SUB | awk '{ print $6 }'`"

TESTFILE_POSTFIX="/USB_30"
TESTFILE=$USB30_MNT$TESTFILE_POSTFIX
echo "USB_30_TEST_SUCCESS" > "$TESTFILE"

returncode=$?

if [ "$returncode" -ne "0" ];then
    echo "USB3.0 write FAIL "
    exit 1
fi
cat "$TESTFILE"
rm "$TESTFILE"
sync

echo
