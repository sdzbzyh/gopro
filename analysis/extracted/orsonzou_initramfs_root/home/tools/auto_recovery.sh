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
BIG_KERNEL=/tmp/_tmp_image_
BIG_KERNEL_BAK=/tmp/_tmp_image_bak
DEV=/dev/mtdblock2
URL_LISTS=""
URL_DEFAULT="http://s1.morega.com/gopro/autorecovery/recovery.bin"
HARDWARE_VERSION=MD-10-0101

verify_image()
{
    [ -f ${BIG_KERNEL} ] || { echo "file not ready:Error 0"; return 1; }
    [ -f ${BIG_KERNEL_BAK} ] || { echo "file not ready:Error 1"; return 1; }
    local file_size=$(dd if=${BIG_KERNEL} bs=1 skip=33 count=4 2>/dev/null | hexdump -C | grep ^00000000  | sed -e 's/\ //g' | cut -c 9-16)
    printf "%d\n" 0x${file_size} > /dev/null || { echo "Bad file size:Error 2"; return 1; }
    echo "file_size=0x${file_size}"
    local crc_32=$(dd if=${BIG_KERNEL} bs=1 skip=37 count=4 2>/dev/null | hexdump -C | grep ^00000000  | sed -e 's/\ //g' | cut -c 9-16)
    echo "file_crc32=0x${crc_32}"
    printf "%d\n" 0x${crc_32} > /dev/null || { echo "Bad file crc32:Error 3"; return 1; }
    local img_size=$(ls -l ${BIG_KERNEL} | awk '{print $5-37}')
    echo "img_size=${img_size}"
    [ $((0x${file_size})) -ne ${img_size} ] && { echo "Bad image size:Error 4"; return 1; }
    local img_crc32=$(crc32 ${BIG_KERNEL_BAK})
    echo "img_crc32=0x${img_crc32}"
    [ $((0x${crc_32})) -ne $((0x${img_crc32})) ] && { echo "Bad image crc32:Error 5"; return 1; }
    echo "Image verified."
    return 0
}

reboot_board()
{
    echo -10 > /sys/class/reset/main_dongle_keepalive
    reboot
    while [ 1 ]; do sleep 10; done
}

check_network()
{
    local checkip_eth0=""
    for num in `seq 10`; do    
        checkip_eth0=`ifconfig | grep ^eth0 -A 1  | tail -n 1 | head -c 20 | tail -c 10`
        if [ "$checkip_eth0" == "inet addr:" ]; then
	    return 0
	else
	    echo "Network not ready,waiting ${num} ..."
	    sleep 6
	fi
    done
    return 1
}

access_NOR_parameter()
{
local mode=$1
local offset=$2
local space=$3  #reserved size
local size=$4  #actual size
local tmp_value=""

    if [ "${mode}" == "r" ] || [ "${mode}" == "R" ]; then
        tmp_value=$(dd if=${DEV} bs=1 skip=$((${offset})) count=${size} 2>/dev/null)
    fi
    echo ${tmp_value}
}

generate_binary_string()
{
    local version=$1
    local bit_length=0
    local value=""
    while [ $bit_length -ne $2 ]; do
        mask=$(( 1<<$bit_length ))
        if [ $(( ${mask}&${version} )) -ne 0 ]; then
            value="$value""1"
        else
            value="$value""0"
        fi
        bit_length=$(( $bit_length + 1 ))
    done
    echo $value
}

get_hardware_version()
{
    local val=$(devmem 0xffeefcc0 32 | grep "0x")
    local version=$(((($val)>>14)&0x1f))
    local binary_version=$(generate_binary_string $version 5)
	#TODO: in case of no HARDWARE_VERSION, set default to 00000
    echo "${binary_version}"
}

get_Firmware_Download_URL()
{
    local version_num=$(get_hardware_version)
    local url_nor=$( access_NOR_parameter r 0x120 480 320 )
    URL1=$( echo "${url_nor}" | awk '{printf $1}' )
    URL2=$( echo "${url_nor}" | awk '{printf $2}' )
    echo "${URL1}" | grep "^http://" > /dev/null || URL1=""
    echo "${URL2}" | grep "^http://" > /dev/null || URL2=""
    URL_LISTS=""
    if [ ! -n "${URL1}" ] && [ ! -n "${URL2}" ]; then 
	echo "Using default URL"
	URL_LISTS=${URL_DEFAULT}
    else
	if [ -n "${URL1}" ]; then
	    if [ "$(echo ${URL1} | grep -Eo '.$')" = "/" ]; then
	        URL_LISTS="${URL1}${version_num}/recovery.bin"
	    else
	 	URL_LISTS="${URL1}/${version_num}/recovery.bin"
	    fi
	fi
	
	if [ -n "${URL2}" ]; then
	    if [ "$(echo ${URL2} | grep -Eo '.$')" = "/" ]; then
	        URL_LISTS="${URL_LISTS} ${URL2}${version_num}/recovery.bin"
	    else
	 	URL_LISTS="${URL_LISTS} ${URL2}/${version_num}/recovery.bin"
	    fi
	fi
    fi
    echo "${URL_LISTS}"
}

check_img()
{
if [ -f $BIG_KERNEL ];then
  echo "check_img(): found file"
  filesize=$(wc -c $BIG_KERNEL | awk '{print $1;}')
  echo "check_img(): found file, Size=$filesize."
  file_head=`head -c 8 $BIG_KERNEL`
  if [ ${file_head} != "KernelV5" ];then
    echo "check_img(): not expected header, remove it"
    rm -rf $BIG_KERNEL
  else
    dd if=${BIG_KERNEL} of=${BIG_KERNEL_BAK} bs=41 skip=1
    verify_image || { echo "check_img(): Image invalid"; rm -rf $BIG_KERNEL; }
    rm -rf ${BIG_KERNEL}
    mv ${BIG_KERNEL_BAK} ${BIG_KERNEL}
	echo "check_img(): found valid image"
  fi
fi
}

get_img_frm_sdcard()
{
echo "get_img_frm_sdcard() >>>"
SD_num=`ls -l /sys/block | grep mmc | wc -l`;echo ${SD_num}
if [ ${SD_num} -ne 0 ];then
  echo "get_img_frm_sdcard(): found MicroSD card."
  # get the device name
  dev_name_root=`ls -l /sys/block | grep mmc | tail -1 | cut -d\> -f2 | cut -d: -f2 | cut -d\/ -f3`; echo "found SD card: ${dev_name_root}"
  cd /sys/block/${dev_name_root}
  dev_root_major=`cat dev | cut -d\: -f1`;echo ${dev_root_major} 
  dev_root_minor=`cat dev | cut -d\: -f2`;echo ${dev_root_minor}
  mknod -m 660 /dev/${dev_name_root} b ${dev_root_major} ${dev_root_minor}
  dev_name_sub=`ls -l | grep ${dev_name_root} | cut -d: -f2 | cut -d\  -f2`;echo ${dev_name_sub}
  cd /sys/block/${dev_name_root}/${dev_name_sub}
  dev_sub_major=`cat dev | cut -d\: -f1`;echo ${dev_sub_major} 
  dev_sub_minor=`cat dev | cut -d\: -f2`;echo ${dev_sub_minor} 
  mknod -m 660 /dev/${dev_name_sub} b ${dev_sub_major} ${dev_sub_minor}
  dev_name=/dev/${dev_name_sub}
  cd /
  mount ${dev_name} /media
  if [ -f /media/recovery.bin ];then
    echo "get_img_frm_sdcard(): found MicroSD card: found recovery.bin"
    cp -f /media/recovery.bin ${BIG_KERNEL}
	check_img
  fi
  umount /media
fi
echo "get_img_frm_sdcard() <<<"
}

get_img_frm_usb()
{
echo "get_img_frm_USB() >>>"
disk_num=`fdisk -l | grep "Disk \/dev\/sd" | wc -l`
if [ ! -f ${BIG_KERNEL} ] && [ ${disk_num} -ge 2 ];then
# get the device name, without the first 's'
    dev_name_short=`cat /proc/diskstats | grep sdb | tail -1 | cut -ds -f2 | cut -d\  -f1`
    dev_name=/dev/s${dev_name_short}
	echo "get_img_frm_USB(): found: dev_name=${dev_name}"
	cd /
	mount ${dev_name} /media
    if [ -f /media/recovery.bin ];then
	  echo "get_img_frm_USB(): dev_name=${dev_name}, found recovery.bin"
      cp -f /media/recovery.bin ${BIG_KERNEL}
	  check_img
    fi
    umount /media
fi
echo "get_img_frm_USB() <<<"
}

get_img_frm_network()
{
echo "get_img_frm_network() >>>"
  get_Firmware_Download_URL
  ret_wget=1
  check_network
  if [ $? -eq 0 ];then
    for list in `echo "${URL_LISTS}"`; do
	echo "get_img_frm_network(): wget Firmware from ${list} ..."
        wget -t 3 -O $BIG_KERNEL -A.bin "${list}" && { ret_wget=0; break; }
    done
  fi
  
  #check download status:
  if [ ${ret_wget} -eq 0 ];then
	check_img
  else
     echo "get_img_frm_network(): download error"
    [ -f $BIG_KERNEL ] && rm -rf $BIG_KERNEL
  fi

 echo "get_img_frm_network() <<<"
}

#######################################################################################
echo "Auto recover: get image,  order: #1-SD card, #2-USB, #3-network server"
[ -f $BIG_KERNEL ] && rm -rf $BIG_KERNEL
get_img_frm_sdcard #1-SD card
[ -f ${BIG_KERNEL} ] || get_img_frm_usb  #2-USB,
[ -f ${BIG_KERNEL} ] || get_img_frm_network #3-network server

if [ -f ${BIG_KERNEL} ];then
  echo "Auto recovery: recovery image on HD"
  [ -f ${BIG_KERNEL} ] && (echo "flashing..."; /home/tools/program_firmware.sh ${BIG_KERNEL}; rm -rf $BIG_KERNEL )
else
 echo "Auto recovery: not image found"
fi

echo "Auto recovery: Step 4: done, reboot..."
reboot_board


