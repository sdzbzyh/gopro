#!/bin/sh

PROG=`basename $0`

echo
echo "HDD read/write test OK" > /mnt/extmnt/hdd_test

returncode=$?

if [ "$returncode" -ne "0" ];then
    echo "HDD write fail"
    exit 1
fi

cat /mnt/extmnt/hdd_test
rm -f /mnt/extmnt/hdd_test
echo
