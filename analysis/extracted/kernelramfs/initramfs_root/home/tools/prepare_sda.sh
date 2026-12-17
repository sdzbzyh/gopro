#!/bin/sh
#****************************************************************************

#  Copyright(c) 2014 by Morega Systems Inc. ALL RIGHTS RESERVED.

#  This Information is proprietary to Morega Systems Inc., Toronto, Ontario
#  (Morega) and MAY NOT be copied by any method or incorporated into
#  another program without the express written consent of Morega. This
#  Information or any portion thereof remains the property of Morega. The
#  Information contained herein is believed to be accurate and Morega
#  assumes no responsibility or liability for its use in any way and conveys
#  no license or title under any patent or copyright and makes no
#  representation or warranty that this Information is free from patent or
#  copyright infringement.

#****************************************************************************
GPT_SECTOR_SIZE=35
MIN_FIRMWARE_SIZE=352
MIN_RESERVED_SIZE=420
MAX_RESERVED_SIZE=500
ACTION=""
if [ $# -eq 1 ]; then
    if [ ! -z "${1##*[!0-9]*}" ]; then
	echo "${1} is a number"
        if [ "${1}" -gt 30 ] && [ "${1}" -le 45 ]; then
	    ACTION="format"
        fi
    elif [ "${1}" = "format" ]; then
	echo "${1} is a command"
	ACTION="format"
    fi
fi
[ -d /sys/devices/platform/xcode-ahci-host0/ata1/host0/target*/*/block/sda ] || { echo "DEVICE not available"; exit 1; }
DEVICE=/dev/sda
DISK_SIZE=$(cat /sys/devices/platform/xcode-ahci-host0/ata1/host0/target*/*/block/sda/size | awk '{printf "%d",$1/2048-1}')
reserved_size=$(parted ${DEVICE} -s unit MB print | grep "^Number" -A 10 | grep "^ 1 " | awk '{printf "%d", $2}')
one_partition=$(parted ${DEVICE} -s unit MB print | grep "^Number" -A 10 | grep "^ 1 ")
two_partitions=$(parted ${DEVICE} -s unit MB print | grep "^Number" -A 10 | grep "^ 2 ")
if [ "${ACTION}" = "format" ] || [ ! -n "${one_partition}" ] || [ -n "${two_partitions}" ] || [ ! -n "${reserved_size}" ] || [ ${reserved_size} -lt ${MIN_FIRMWARE_SIZE} ] ||  [ ${reserved_size} -gt ${MAX_RESERVED_SIZE} ]; then
    cd /root
    echo "Umount ${DEVICE}... reserved size:${reserved_size}M DISK_SIZE:${DISK_SIZE}M. "
    umount -l ${DEVICE}1
    umount -l ${DEVICE}2
    umount -l ${DEVICE}3
    echo "Erase old Partitions of ${DEVICE}"
    dd if=/dev/zero of=${DEVICE} count=${GPT_SECTOR_SIZE}
    echo "Partition device ${DEVICE}"
    parted ${DEVICE} -s mklabel gpt
    parted ${DEVICE} -s mkpart primary ${MIN_RESERVED_SIZE}M ${DISK_SIZE}M
    sleep 2
    umount -l ${DEVICE}1
    sleep 2
    echo "Format device ${DEVICE}1"
    mkfs.ext4 ${DEVICE}1
    [ "${ACTION}" = "format" ] && exit 0 || exit 1
else
    echo "reserved size ${reserved_size}M is OK"
    blkid ${DEVICE}1 | grep 'TYPE="ext4"' || { mkfs.ext4 ${DEVICE}1; exit 1; }
    e2fsck -y ${DEVICE}1 || { mkfs.ext4 ${DEVICE}1; exit 1; }
fi
echo "Finished"

