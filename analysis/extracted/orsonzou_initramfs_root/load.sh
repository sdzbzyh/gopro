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

IMG_OFFSET1=4096    #sector 0x1000
IMG_OFFSET2=335872  #sector 0x52000
IMG_DEVICE=/dev/sda
TMP_ROOTFS=/tmp/rootfs.squash
TMP_MOREGSFW=/tmp/moregafw.tar
MAXIMUM_SIZE=167772160
ENCRYPTED_FS=no

mount_encrypted_squash()
{
APP_LOOP_DEV=/dev/loop3
image_name=${esquash_rootfs}
key_file=/etc/key.bin
md_name=crypt_apps
newroot=/newroot

    [ -f ${image_name} ] || { echo "${image_name} not found"; return 1; }
    losetup ${APP_LOOP_DEV} ${image_name} || return 1
    cryptsetup luksOpen ${APP_LOOP_DEV} ${md_name} -d ${key_file} || return 1
    [ -d ${newroot} ] || mkdir ${newroot}  
    mount /dev/mapper/${md_name} ${newroot}
    mount -t devtmpfs devtmpfs ${newroot}/dev
    cp -af /etc/system_key.bin ${newroot}/dev/.
    [ -f ${TMP_MOREGSFW} ] && mv -f ${TMP_MOREGSFW} ${newroot}/dev/.
    return 0
}

mount_squash()
{
image_name=${esquash_rootfs}
newroot=/newroot

    [ -f ${image_name} ] || { echo "${image_name} not found"; return 1; }
    [ -d ${newroot} ] || mkdir ${newroot}  
    mount -t squashfs ${image_name} ${newroot}
    mount -t devtmpfs devtmpfs ${newroot}/dev
    cp -af /etc/system_key.bin ${newroot}/dev/.
    [ -f ${TMP_MOREGSFW} ] && mv -f ${TMP_MOREGSFW} ${newroot}/dev/.
    return 0
}

mount_rewritable_from_squash()
{
image_name=${esquash_rootfs}
newroot=/newroot
tmp_squash=/tmp_newroot 
sda1_mountpoint=/mnt/esquash/sda1_newroot

    [ -f ${image_name} ] || { echo "${image_name} not found"; return 1; }
    [ -d ${tmp_squash} ] || mkdir ${tmp_squash}  
    mount -t squashfs ${image_name} ${tmp_squash}
    	
    [ -d ${sda1_mountpoint} ] && rm -rf ${sda1_mountpoint}
    mkdir ${sda1_mountpoint}
    cp -af  ${tmp_squash} ${sda1_mountpoint}
    umount ${tmp_squash}

    [ -d ${newroot} ] || mkdir ${newroot}
    mount ${sda1_mountpoint}/${tmp_squash} ${newroot}

    mount -t devtmpfs devtmpfs ${newroot}/dev
    cp -af /etc/system_key.bin ${newroot}/dev/.
    [ -f ${TMP_MOREGSFW} ] && mv -f ${TMP_MOREGSFW} ${newroot}/dev/.
    return 0
}

mount_root()
{
    newroot=/newroot
    [ -d ${newroot} ] || mkdir ${newroot}
    mount ${root} ${newroot} || return 1
    [ -d ${newroot}/mnt/extmnt ] || mkdir -p ${newroot}/mnt/extmnt
    mount -t devtmpfs devtmpfs ${newroot}/dev
    cp -af /etc/system_key.bin ${newroot}/dev/.
    return 0
}

get_clear_rootfs()
{
local head_tail_size=60
local name_size=22
local head_size=26
local tail_size=34
local fw_offset=$1

    local kernel_size=$(dd if=${IMG_DEVICE} skip=$((${fw_offset})) count=1 2>/dev/null | tail -c +$((${name_size}+1)) | head -c 4 | hexdump -C | grep ^00000000 | cut -d " " -f 3-6 | sed -e 's/\ //g')
    printf "%d\n" 0x${kernel_size} > /dev/null || { echo "Bad clear image:Error 0"; return 1; }
    [ $((0x${kernel_size})) -eq 0 ] && { echo "kernel size is 0"; return 1; }
    kernel_size=$((0x${kernel_size}+${head_tail_size}))
    [ ${kernel_size} -gt ${MAXIMUM_SIZE} ] && { echo "kernel size is over 160M"; return 1; }
    local rootfs_name=$(dd if=${IMG_DEVICE} skip=$((${fw_offset}+${kernel_size}/512)) count=2 2>/dev/null | tail -c +$((${kernel_size}%512+1)) | head -c ${name_size} | strings)
    [ "${rootfs_name}" = "rootfs" ] || { echo "can't find rootfs"; return 1; }
    local rootfs_size=$(dd if=${IMG_DEVICE} skip=$((${fw_offset}+${kernel_size}/512)) count=2 2>/dev/null | tail -c +$((${name_size}+${kernel_size}%512 +1)) | head -c 4 | hexdump -C | grep ^00000000 | cut -d " " -f 3-6 | sed -e 's/\ //g')
    printf "%d\n" 0x${rootfs_size} > /dev/null || { echo "Bad clear image:Error 1"; return 1; }
    [ $((0x${rootfs_size})) -eq 0 ] && { echo "rootfs size is 0"; return 1; }
    rootfs_size=$((0x${rootfs_size}+${head_tail_size}))
    [ ${rootfs_size} -gt ${MAXIMUM_SIZE} ] && { echo "rootfs size is over 160M"; return 1; }
    local rootfs_md5_size=$(dd if=${IMG_DEVICE} skip=$((${fw_offset}+(${kernel_size}+${rootfs_size}-${tail_size})/512 )) count=2 2>/dev/null | tail -c +$(( (${kernel_size}+${rootfs_size}-${tail_size})%512 +1 )) | head -c 2 | hexdump -C | grep ^00000000 | cut -d " " -f 3-4 | sed -e 's/\ //g')
    printf "%d\n" 0x${rootfs_md5_size} > /dev/null || { echo "Bad clear image:Error 2"; return 1; }
    rootfs_md5_size=$((0x${rootfs_md5_size}))
    [ ${rootfs_md5_size} -ne 32 ] && { echo "rootfs md5 size wrong: rootfs_size=${rootfs_size}"; return 1; }
    local rootfs_md5=$(dd if=${IMG_DEVICE} skip=$((${fw_offset}+(${kernel_size}+${rootfs_size}-32)/512)) count=2 2>/dev/null | tail -c +$(( (${kernel_size}+${rootfs_size}-32)%512 +1)) | head -c ${rootfs_md5_size})
    local rootfs_md5_cal=$(dd if=${IMG_DEVICE} skip=$((${fw_offset}+${kernel_size}/512)) count=$(((${rootfs_size}-${tail_size})/512+4)) 2>/dev/null | tail -c +$((${kernel_size}%512+1)) | head -c $((${rootfs_size}-${tail_size})) | md5sum | cut -c 1-32)
    [ "${rootfs_md5}" = "${rootfs_md5_cal}" ] || { echo "rootfs md5 verification error"; return 1; }
    dd if=${IMG_DEVICE} skip=$((${fw_offset}+${kernel_size}/512)) count=$(((${rootfs_size}-${tail_size})/512+4)) 2>/dev/null | tail -c +$((${kernel_size}%512+${head_size}+1)) | head -c $((${rootfs_size}-${head_tail_size})) > ${TMP_ROOTFS}
    echo "#Clear RootFS verified!"
    return 0
}

get_clear_moregafw()
{
local head_tail_size=60
local name_size=22
local head_size=26
local tail_size=34
local fw_offset=$1
local moregafw_offset=0

    local kernel_size=$(dd if=${IMG_DEVICE} skip=$((${fw_offset})) count=1 2>/dev/null | tail -c +$((${name_size}+1)) | head -c 4 | hexdump -C | grep ^00000000 | cut -d " " -f 3-6 | sed -e 's/\ //g')
    printf "%d\n" 0x${kernel_size} > /dev/null || { echo "Bad fw image:Error 0"; return 1; }
    [ $((0x${kernel_size})) -eq 0 ] && { echo "kernel size is 0"; return 1; }
    kernel_size=$((0x${kernel_size}+${head_tail_size}))
    [ ${kernel_size} -gt ${MAXIMUM_SIZE} ] && { echo "kernel size is over 160M"; return 1; }
    local rootfs_name=$(dd if=${IMG_DEVICE} skip=$((${fw_offset}+${kernel_size}/512)) count=2 2>/dev/null | tail -c +$((${kernel_size}%512+1)) | head -c ${name_size} | strings)
    [ "${rootfs_name}" = "rootfs" ] || { echo "can't find rootfs"; return 1; }
    local rootfs_size=$(dd if=${IMG_DEVICE} skip=$((${fw_offset}+${kernel_size}/512)) count=2 2>/dev/null | tail -c +$((${name_size}+${kernel_size}%512 +1)) | head -c 4 | hexdump -C | grep ^00000000 | cut -d " " -f 3-6 | sed -e 's/\ //g')
    printf "%d\n" 0x${rootfs_size} > /dev/null || { echo "Bad fw image:Error 1"; return 1; }
    [ $((0x${rootfs_size})) -eq 0 ] && { echo "rootfs size is 0"; return 1; }
    rootfs_size=$((0x${rootfs_size}+${head_tail_size}))
    [ ${rootfs_size} -gt ${MAXIMUM_SIZE} ] && { echo "rootfs size is over 160M"; return 1; }
    moregafw_offset=$((${kernel_size}+${rootfs_size}))
    [ ${moregafw_offset} -gt ${MAXIMUM_SIZE} ] && { echo "size is wrong"; return 1; }

    local moregafw_name=$(dd if=${IMG_DEVICE} skip=$((${fw_offset}+${moregafw_offset}/512)) count=2 2>/dev/null | tail -c +$((${moregafw_offset}%512+1)) | head -c ${name_size} | strings)
    [ "${moregafw_name}" = "moregafw_tar" ] || { echo "can't find moregfw"; return 1; }
    local moregafw_size=$(dd if=${IMG_DEVICE} skip=$((${fw_offset}+${moregafw_offset}/512)) count=2 2>/dev/null | tail -c +$((${name_size}+${moregafw_offset}%512 +1)) | head -c 4 | hexdump -C | grep ^00000000 | cut -d " " -f 3-6 | sed -e 's/\ //g')
    printf "%d\n" 0x${moregafw_size} > /dev/null || { echo "Bad fw image:Error 2"; return 1; }
    [ $((0x${moregafw_size})) -eq 0 ] && { echo "moregafw size is 0"; return 1; }
    moregafw_size=$((0x${moregafw_size}+${head_tail_size}))
    [ ${moregafw_size} -gt ${MAXIMUM_SIZE} ] && { echo "moregafw size is over 160M"; return 1; }
    
    local moregafw_md5_size=$(dd if=${IMG_DEVICE} skip=$((${fw_offset}+(${moregafw_offset}+${moregafw_size}-${tail_size})/512 )) count=2 2>/dev/null | tail -c +$(( (${moregafw_offset}+${moregafw_size}-${tail_size})%512 +1 )) | head -c 2 | hexdump -C | grep ^00000000 | cut -d " " -f 3-4 | sed -e 's/\ //g')
    printf "%d\n" 0x${moregafw_md5_size} > /dev/null || { echo "Bad fw image:Error 3"; return 1; }
    moregafw_md5_size=$((0x${moregafw_md5_size}))
    [ ${moregafw_md5_size} -ne 32 ] && { echo "rootfs md5 size wrong: moregafw_size=${moregafw_size}"; return 1; }
    local moregafw_md5=$(dd if=${IMG_DEVICE} skip=$((${fw_offset}+(${moregafw_offset}+${moregafw_size}-32)/512)) count=2 2>/dev/null | tail -c +$(( (${moregafw_offset}+${moregafw_size}-32)%512 +1)) | head -c ${moregafw_md5_size})
    local moregafw_md5_cal=$(dd if=${IMG_DEVICE} skip=$((${fw_offset}+${moregafw_offset}/512)) count=$(((${moregafw_size}-${tail_size})/512+4)) 2>/dev/null | tail -c +$((${moregafw_offset}%512+1)) | head -c $((${moregafw_size}-${tail_size})) | md5sum | cut -c 1-32)
    [ "${moregafw_md5}" = "${moregafw_md5_cal}" ] || { echo "moregafw md5 verification error"; return 1; }
    dd if=${IMG_DEVICE} skip=$((${fw_offset}+${moregafw_offset}/512)) count=$(((${moregafw_size}-${tail_size})/512+4)) 2>/dev/null | tail -c +$((${moregafw_offset}%512+${head_size}+1)) | head -c $((${moregafw_size}-${head_tail_size})) > ${TMP_MOREGSFW}
    echo "#Clear moregafw.tar verified!"
    return 0
}

load()
{
    echo "enter load.sh"
    echo "root: ${root}"
    echo "rootdelay: ${rootdelay}"
    echo "init: ${init}"
    echo "#Mount the root device"
    local root_sel=squash
    local offset=0
    if [ "${root_sel}" = "root" ]; then
	mount_root || { umount ${root}; return 1; }
	get_clear_moregafw  ${IMG_OFFSET1}
        [ -f ${TMP_MOREGSFW} ] && mv -f ${TMP_MOREGSFW} ${newroot}/dev/.
    elif [ "${root_sel}" = "squash" ]; then
	for offset in ${IMG_OFFSET1} ${IMG_OFFSET2}; do
	    local kernel_name=$(dd if=${IMG_DEVICE} skip=${offset} count=1 2>/dev/null | head -c 22 | strings)
	    if [ "${kernel_name}" = "kernel_initrd" ]; then
	 	echo "clear system, get rootfs from ${offset}"
	 	get_clear_rootfs ${offset} && { offset=1; break; }
    	    fi
	done
        [ ${offset} -eq 1 ] || return 1

	for offset in ${IMG_OFFSET1} ${IMG_OFFSET2}; do
	    local kernel_name=$(dd if=${IMG_DEVICE} skip=${offset} count=1 2>/dev/null | head -c 22 | strings)
	    if [ "${kernel_name}" = "kernel_initrd" ]; then
	        echo "clear system, get moregafw from ${offset}"
	        get_clear_moregafw ${offset} && { offset=1; break; }
            fi
	done
        [ ${offset} -eq 1 ] || return 1

        [ -d /mnt/esquash ] || mkdir -p /mnt/esquash
        mount ${root} /mnt/esquash
	space_used=$(df /mnt/esquash/ | tail -n 1 | awk '{ print $5; }')
	echo "HDD space_used=${space_used}"
	if [ "${space_used}" = "100%" ]; then
	    echo "#No enough space left for ST firmware. Removing files..."
	    rm -rf /mnt/esquash/system/Crash_CoreDump/*
	    rm -rf /mnt/esquash/system/.debugLog/*
	    rm -rf /mnt/esquash/system/tmp
	    space_used=$(df /mnt/esquash/ | tail -n 1 | awk '{ print $5; }')
            echo "HDD space_used(2)=${space_used}"
	    if [ "${space_used}" = "100%" ]; then
		rm -rf /mnt/esquash/system
	    fi
	fi
        if [ -f ${TMP_ROOTFS} ]; then
            diff -q ${TMP_ROOTFS} ${esquash_rootfs} > /dev/null || { echo "#rootfs differ"; cp -f ${TMP_ROOTFS} ${esquash_rootfs}; }
	    rm -rf ${TMP_ROOTFS}
	    if [ `echo ${ST_DEBUG_MODE} | grep "^ST_DEBUG=ON"` ]; then
	        mount_rewritable_from_squash  #debug release
	    else
                #mount_encrypted_squash #encrypted (do not implement on GoPro)
		mount_squash  #nomal release
	    fi
	else
	    { umount ${root}; return 1; }
	fi
    fi
    echo "exit load.sh"
    return 0
}

#get_clear_rootfs  ${IMG_OFFSET1};get_clear_rootfs  ${IMG_OFFSET2};get_clear_moregafw  ${IMG_OFFSET1};get_clear_moregafw  ${IMG_OFFSET2}

