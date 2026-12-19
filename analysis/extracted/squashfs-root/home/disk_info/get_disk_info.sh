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
VERBOSE=0
DISK_INFO_OUTPUT=/tmp/GoPro_Disk_Info.xml

debug()
{
    [ ${VERBOSE} -eq 1 ] && echo "DEBUG: $@"
}

df_partition()
{
    local PART=$1
    local SIZE=0
    local MOUNT=""
    echo -e "\t\t<Partition name=\""${PART}"\">" >> ${DISK_INFO_OUTPUT}
    echo -e "\t\t\t<DEVNAME>/dev/${PART}</DEVNAME>" >> ${DISK_INFO_OUTPUT}
    df /dev/${PART} | grep "^/dev/${PART}" | awk '{printf "\t\t\t<DEVSIZE>%dMB</DEVSIZE>\n",$2/1024}' >> ${DISK_INFO_OUTPUT}
    df /dev/${PART} | grep "^/dev/${PART}" | awk '{printf "\t\t\t<USEDSIZE>%dMB</USEDSIZE>\n",$3/1024}' >> ${DISK_INFO_OUTPUT}
    df /dev/${PART} | grep "^/dev/${PART}" | awk '{printf "\t\t\t<AVAILABLE_SIZE>%dMB</AVAILABLE_SIZE>\n",$4/1024}' >> ${DISK_INFO_OUTPUT}
    df /dev/${PART} | grep "^/dev/${PART}" | awk '{printf "\t\t\t<USE_PERCENT>%d</USE_PERCENT>\n",$5}' >> ${DISK_INFO_OUTPUT}
    MOUNT=$(df /dev/${PART} | grep "^/dev/${PART}" | awk '{print $6}' | tr -d " ")
    echo -e "\t\t\t<MOUNTED_ON>${MOUNT}</MOUNTED_ON>" >> ${DISK_INFO_OUTPUT}
    udevadm info --query=property --name=/dev/${PART} | egrep "^ID_FS_TYPE=|^ID_FS_LABEL=" | awk -F = '{print "\t\t\t<"$1">" $2 "</"$1">"}'>>  ${DISK_INFO_OUTPUT}
    echo -e "\t\t</Partition>" >> ${DISK_INFO_OUTPUT}
}

unmounted_partition()
{
    local PART=$1
    local DEVPATH=$(udevadm info --query=property --name=/dev/${DISK} | egrep "^DEVPATH=" | awk -F = '{print "/sys" $2}')
    local SIZE=$(cat ${DEVPATH}/size)
    SIZE=$((SIZE/2048))
    echo -e "\t\t<Partition name=\""${PART}"\">" >> ${DISK_INFO_OUTPUT}
    echo -e "\t\t\t<DEV_SIZE>${SIZE}MB</DEV_SIZE>" >> ${DISK_INFO_OUTPUT}
    udevadm info --query=property --name=/dev/${PART} | egrep "^ID_FS_TYPE=|^ID_FS_LABEL=|^DEVNAME=" | awk -F = '{print "\t\t\t<"$1">" $2 "</"$1">"}' >>  ${DISK_INFO_OUTPUT}
    echo -e "\t\t</Partition>" >> ${DISK_INFO_OUTPUT}
}

get_disk_size()
{
    local DEVPATH=$1
    [ -f ${DEVPATH}/size ] && cat ${DEVPATH}/size | awk '{printf "\t\t<DEVSIZE>%dMB</DEVSIZE>\n",$1/2048}' >> ${DISK_INFO_OUTPUT}
}

get_partition_info()
{
    local DEVPATH=$1
    local DISK=$2
    local PART=""
    local DISK_PART=$(ls ${DEVPATH} | grep ${DISK})
    if [ -n "${DISK_PART}" ]; then
	for PART in ${DISK_PART}; do
	    debug "PARTITION=" ${PART}
	    df /dev/${PART} | grep "^/dev/${PART}" > /dev/null
	    if [ $? -eq 0 ]; then
		df_partition ${PART}
	    else
		unmounted_partition ${PART}
	    fi
	done
    fi
}

end_separator()
{
    local DISK=$1
    echo -e "\t</Disk>" >> ${DISK_INFO_OUTPUT}
}

ATA_Disk_Info()
{
    local DEVPATH=$1
    local DISK=$2
    echo -e "\t\t<Interface>ATA</Interface>" >> ${DISK_INFO_OUTPUT}
    udevadm info --query=property --name=/dev/${DISK} | egrep "^ID_MODEL=|^ID_SERIAL=|^ID_REVISION=|^DEVTYPE=|^DEVNAME=" | awk -F = '{print "\t\t<"$1">" $2 "</"$1">"}' >> ${DISK_INFO_OUTPUT}
    udevadm info --query=property --name=/dev/${DISK} | egrep "^ID_ATA_FEATURE_SET_SMART" | awk -F = '{print "\t\t<"$1">" $2 "</"$1">"}' >> ${DISK_INFO_OUTPUT}
    get_disk_size ${DEVPATH}
    get_partition_info ${DEVPATH} ${DISK}
}

USB_Flash_Info()
{
    local DEVPATH=$1
    local DISK=$2
    echo -e "\t\t<Interface>USB</Interface>" >> ${DISK_INFO_OUTPUT}
    udevadm info --query=property --name=/dev/${DISK} | egrep "^ID_MODEL=|^ID_SERIAL=|^ID_REVISION=|^DEVTYPE=|^DEVNAME=|^ID_VENDOR=" | awk -F = '{print "\t\t<"$1">" $2 "</"$1">"}'>> ${DISK_INFO_OUTPUT}
    get_disk_size ${DEVPATH}
    get_partition_info ${DEVPATH} ${DISK}
}

DISK_LIST=$(cat /proc/partitions | egrep "sd[a-z]|mmcblk" | awk '{if ($2=="0" || $2=="16" || $2=="32" || $2=="48"|| $2=="64" || $2=="80" || $2=="96" || $2=="112") print $4}')
debug "Disk List:" ${DISK_LIST}
echo "<Disk_Info>" > ${DISK_INFO_OUTPUT}
for DISK in ${DISK_LIST}; do
    echo -e  "\t<Disk name=\""${DISK}"\">" >> ${DISK_INFO_OUTPUT}
    DEVPATH=$(udevadm info --query=property --name=/dev/${DISK} | egrep "^DEVPATH=" | awk -F = '{print "/sys" $2}')
    debug "Disk:" ${DISK} "DEVPATH=" ${DEVPATH}
    echo ${DISK} | grep "^mmcblk" > /dev/null
    if [ $? -eq 0 ]; then  #SD Card
	echo -e "\t\t<Interface>mmc</Interface>" >> ${DISK_INFO_OUTPUT}
        udevadm info --query=property --name=/dev/${DISK} | egrep "^ID_NAME=|^ID_SERIAL=|^DEVNAME=|^DEVTYPE=" | awk -F = '{print "\t\t<"$1">" $2 "</"$1">"}' >> ${DISK_INFO_OUTPUT}
        get_disk_size ${DEVPATH}
        get_partition_info ${DEVPATH} ${DISK}
	end_separator ${DISK}
	continue
    fi
    echo ${DISK} | grep "^sd[a-z]" > /dev/null || continue
    echo ${DEVPATH} | grep "/sys/devices/platform/xcode-ahci-host[0-9]/ata[0-9]" > /dev/null
    if [ $? -eq 0 ]; then #ata HD
	ATA_Disk_Info ${DEVPATH} ${DISK}
	end_separator ${DISK}
	continue 
    fi
    echo ${DEVPATH} | egrep "/sys/devices/platform/sduh-ehci/usb[0-9]|/sys/devices/platform/xhci-hcd/usb[0-9]" > /dev/null
    if [ $? -eq 0 ]; then #usb Flash/Disk
	udevadm info --query=property --name=/dev/${DISK} | grep "^ID_BUS=ata" > /dev/null
	if [ $? -eq 0 ]; then
	    ATA_Disk_Info ${DEVPATH} ${DISK}
	    end_separator ${DISK}        
	    continue  
	fi
	udevadm info --query=property --name=/dev/${DISK} | grep "^ID_BUS=usb" > /dev/null
	if [ $? -eq 0 ]; then
	    USB_Flash_Info ${DEVPATH} ${DISK}
	    end_separator ${DISK}        
	    continue  
	fi
    fi
done
echo "</Disk_Info>" >> ${DISK_INFO_OUTPUT}

