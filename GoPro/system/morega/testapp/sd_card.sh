#!/bin/sh

PROG=`basename $0`

SD_num=`ls -l /sys/block | grep mmc | wc -l`
if [ ${SD_num} -lt 1 ];then
	echo -e "There is no MicroSD card plugged.\n"
	exit 1
fi

df | grep ^\/dev\/mmc | awk '{print "MicroSD card "$1" is mounted to "$6;}'
SD_MNT="`df | grep ^\/dev\/mmc | awk '{print $6}'`"

TESTFILE_POSTFIX="/SD_TEST"
TESTFILE=$SD_MNT$TESTFILE_POSTFIX
echo "SD_CARD_TEST_SUCCESS" > "$TESTFILE"

returncode=$?

if [ "$returncode" -ne "0" ];then
    echo "SD card write FAIL "
    exit 1
fi
cat "$TESTFILE"
rm "$TESTFILE"
sync

echo
