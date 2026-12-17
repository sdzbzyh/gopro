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
VERBOSE=1 #if VERBOSE=1, permanent enable it.  if VERBOSE=0, serial unlock key would enable it.VERBOSE=0
UDEVD_DEBUG_LOG=/system/1210sheppard_debug.log

debug()
{
    [ ${VERBOSE} -eq 1 ] && echo "UDEVD: $@" >> ${UDEVD_DEBUG_LOG}
}

mount_disk()
{
    local mount_options="nosuid,nodev"

    debug "mount FS_TYPE=${FS_TYPE},DEVICE_NAME=${DEVICE_NAME}, MOUNT_POINT=${MOUNT_POINT}"
    if [ "${FS_TYPE}" = "ntfs" ]; then
        /sbin/mount.ntfs-3g -o "${mount_options}" ${DEVICE_NAME} ${MOUNT_POINT}
        if [ $? -eq 0 ]; then 
	    debug "mount.ntfs-3g ${DEVICE_NAME} ${MOUNT_POINT} OK"
        fi
    elif [ "${FS_TYPE}" = "exfat" ]; then
        /usr/sbin/mount.exfat -o "${mount_options}" ${DEVICE_NAME} ${MOUNT_POINT}
        if [ $? -eq 0 ]; then 
	    debug "mount.exfat ${DEVICE_NAME} ${MOUNT_POINT} OK"
        fi
    else
        /bin/mount -t ${FS_TYPE} -o "${mount_options}" ${DEVICE_NAME} ${MOUNT_POINT}
        if [ $? -eq 0 ]; then 
	    debug "mount ${FS_TYPE} ${DEVICE_NAME} ${MOUNT_POINT} OK"
        fi
    fi
}

remove_disk()
{
    debug "unmount ${MOUNT_POINT}..."
    /bin/umount -l ${MOUNT_POINT}
    /bin/rmdir ${MOUNT_POINT}
    if [ $? -eq 0 ]; then 
	debug "unmount ${MOUNT_POINT} OK"
    fi
}

disk_notify()
{
local buffer_events_file=/tmp/devevents_buffer.tmp
local devents_socket=/root/devevents

    if [ -e ${devents_socket} ]; then
        socket tcp ${devents_socket} "${ACTION},""${DEVICE_NAME},""${SERIAL_NO},""${BUS_NAME},""${PARTITION},""${MOUNT_POINT},"
        debug "socket tcp ${devents_socket} ${ACTION},${DEVICE_NAME},${SERIAL_NO},${BUS_NAME},${PARTITION},${MOUNT_POINT}," 
    else
	echo "${ACTION},${DEVICE_NAME},${SERIAL_NO},${BUS_NAME},${PARTITION},${MOUNT_POINT}," >> ${buffer_events_file}
	debug "socket ${devents_socket} not ready:${ACTION},${DEVICE_NAME},${SERIAL_NO},${BUS_NAME},${PARTITION},${MOUNT_POINT}," 
    fi
}

reset_button_pressed()
{
local devents_socket=/root/devevents

    if [ -e ${devents_socket} ]; then
        socket tcp ${devents_socket} "reset_btn_active"
        debug "socket tcp ${devents_socket} reset_btn_active"     
    else
        debug "socket ${devents_socket} not ready:reset_btn_active"
    fi
}

dd if=/dev/mtdblock2 skip=$((0x10000/512)) count=1 2>/dev/null | head -c 11 | grep "^ST_DEBUG=ON" && VERBOSE=1
if [ "$1" = "add" ]; then
    FS_TYPE=$2
    DEVICE_NAME=$3
    MOUNT_POINT=$4
    mount_disk
elif [ "$1" = "remove" ]; then
    MOUNT_POINT=$2
    remove_disk
elif [ "$1" = "notify" ]; then
    ACTION=$2
    DEVICE_NAME=$3
    MOUNT_POINT=$4
    echo ${DEVICE_NAME} | grep "mmcblk"
    if [ $? -eq 0 ]; then
	BUS_NAME=SD
	SERIAL_NO=$5
    else
        BUS_NAME=$(echo $5 | tr  '[a-z]' '[A-Z]')
        if [ $# -eq 7 ]; then
            SERIAL_NO=$7
        else
            SERIAL_NO=$6
        fi
    fi
    i=$((${#DEVICE_NAME}-1))
    PARTITION=${DEVICE_NAME:$i:1}
    echo "${PARTITION}" | grep -E ^\-?[0-9]?\.?[0-9]+$ || PARTITION=0
    disk_notify
elif [ "$1" = "reset_btn_active" ]; then
    reset_button_pressed
else
    debug "Do nothing in /mnt/list.sh"
fi
