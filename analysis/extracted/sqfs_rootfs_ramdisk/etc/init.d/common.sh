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

HDD_SYS_DEV=/dev/sda1
APPS_MT=/mnt/extmnt
SWAPFILE=.swapfile
APP_LOOP_DEV=/dev/loop3
AES_SYSTEM_IMG=/mnt/extmnt/.system.img
SYSTEM_LOOP_DEV=/dev/loop4
ENCRYPTED_FS=no

create_device_nodes()
{
    [ -b /dev/sda ]  || mknod /dev/sda  b 8 0
    [ -b /dev/sda1 ] || mknod /dev/sda1 b 8 1
    [ -b /dev/sda2 ] || mknod /dev/sda2 b 8 2
    [ -b /dev/sda3 ] || mknod /dev/sda3 b 8 3
    [ -b ${APP_LOOP_DEV} ] || mknod ${APP_LOOP_DEV} b 7 3
    [ -b ${SYSTEM_LOOP_DEV} ] || mknod ${SYSTEM_LOOP_DEV} b 7 4
}

reset_to_default()
{
    local hdd_mt=/mnt/hdd_sda1
    echo "erase HDD"
    /home/tools/prepare_sda.sh
    if [ $? -eq 0 ]; then
	e2fsck -y ${HDD_SYS_DEV}
	[ -d ${hdd_mt} ] || mkdir -p ${hdd_mt}
	mount ${HDD_SYS_DEV} ${hdd_mt} && { rm -rf ${hdd_mt}/.system.img ${hdd_mt}/.swapfile; }
	umount ${HDD_SYS_DEV}
    fi
    echo "reset_to_default done."
    echo "reboot"
    reboot
    sleep 20 
}
