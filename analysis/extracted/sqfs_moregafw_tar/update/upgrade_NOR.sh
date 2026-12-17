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

UBOOT_DEVICE=/dev/mtdblock0
UBOOT_OFFSET_1=0x90000
UBOOT_OFFSET_2=0x110000
MAX_UBOOT_SIZE=458752
IMAGE_TMP=$(mktemp /tmp/update_image.XXXXXX)
IMAGE_UBOOT_TMP=$(mktemp /tmp/update_uboot_image.XXXXXX)
NOR_KERNEL_DEVICE=/dev/mtdblock1
MAX_NORKERNEL_SIZE=6619136
TMP_VERSION=0.0.0
DEBUG_LOG=/system/1210sheppard_debug.log
VERBOSE=1
FORCE="no"
UBOOTUPDATE="no"
NORUPDATE="yes"

debug()
{
    if [ "${VERBOSE}" = "1" ]; then
        echo "UPDATE: $@" | tee -a ${DEBUG_LOG}
    fi
}

get_uimage_vernum() 
{
    local device_name=$1
    local image_offset=$2
    local max_image_size=$3

    #magic number
    TMP_VERSION=0.0.0
    local magic_num=$(dd if=${device_name} skip=$((${image_offset}/512)) count=1 2>/dev/null | head -c 4 | hexdump -C | grep ^00000000 | cut -d " " -f 3-6 | sed -e 's/\ //g')
    debug "magic_num=${magic_num}"
    [ "${magic_num}" = "27051956" ] || { echo "Wrong Magic Num"; return 1; }
    #size
    local tail_offset=$(dd if=${device_name} skip=$((${image_offset}/512)) count=1 2>/dev/null | tail -c +13 | head -c 4 | hexdump -C | grep ^00000000 | cut -d " " -f 3-6 | sed -e 's/\ //g')
    debug "tail_offset_b=${tail_offset}"
    if [ $((0x${tail_offset})) -le 0 ] || [ $((0x${tail_offset})) -ge ${max_image_size} ]; then
    { echo "Wrong Image size:${tail_offset}"; return 1; }
    fi
    tail_offset=$((${image_offset}+0x${tail_offset}+64+1))
    debug "tail_offset_a=${tail_offset}"
    local version_name=$(dd if=${device_name} skip=$((${tail_offset}/512)) count=2 2>/dev/null | tail -c +$((${tail_offset}%512+1)) | head -c 48 | strings)
    debug "version_name_b=${version_name}"
    version_name=$(echo "${version_name}" | awk '/_v/ && /supertube/ && /\.svn/')
    [ -n "${version_name}" ] || { echo "Wrong version name"; return 1; }
    version_name=${version_name%%.svn*}
    version_name=${version_name##*_v}
    version_name=$(echo ${version_name} | sed -e 's/[^[[:digit:]]]//g' | tr -d 'p')
    debug "version_name_a=${version_name}"
    TMP_VERSION=${version_name}
    return 0
}

compare_version()
{
    # $1 is the update version
    # $2 is the current version
    local update=$1
    local current=$2
    [ "${update}" = "${current}" ] && { debug "Same version"; return 0; }
    # Old style version schema (eg. 0.5.p13)
    # New firmware updates will not support old style version schema

    # New style version schema (eg. ST1.01.00.00.01)
    local current_product_str=$(echo ${current} | cut -d '.' -f 1)
    local current_product_num=$(echo ${current} | cut -d '.' -f 2)
    local current_major=$(echo ${current} | cut -d '.' -f 3)
    local current_minor=$(echo ${current} | cut -d '.' -f 4)
    local current_patch=$(echo ${current} | cut -d '.' -f 5)

    local update_product_str=$(echo ${update} | cut -d '.' -f 1)
    local update_product_num=$(echo ${update} | cut -d '.' -f 2)
    local update_major=$(echo ${update} | cut -d '.' -f 3)
    local update_minor=$(echo ${update} | cut -d '.' -f 4)
    local update_patch=$(echo ${update} | cut -d '.' -f 5)

    # Check that the update is using the new version schema
    if [ -z ${update_minor} ] && [ "${update_product_str}" != "ST1" ]; then
        return 0
    else
        # If current version is using old style version schema, update it
        if [ -z ${current_minor} ] && [ "${current_product_str}" != "ST1" ]; then
            return 1
        fi

        if [ ${update_major} -gt ${current_major} ]; then
            return 1
        elif [ ${update_major} -lt ${current_major} ]; then
            return 0
        else
            if [ ${update_minor} -gt ${current_minor} ]; then
                return 1
            elif [ ${update_minor} -lt ${current_minor} ]; then
                return 0
            else
                if [ ${update_patch} -gt ${current_patch} ]; then
                    return 1
                else
                    return 0
                fi
            fi
        fi
    fi
}

verify_uboot_image()
{
    local image_offset=$1
    local max_image_size=$2
    
    local_tmp=$(mktemp /tmp/update_uboot_header.XXXXXX)

    local_tmp1=$(mktemp /tmp/update_uboot_header.XXXXXX)
    local_tmp2=$(mktemp /tmp/update_uboot_header.XXXXXX)

    #read out header from device
    dd if=${UBOOT_DEVICE} of=${IMAGE_UBOOT_TMP} bs=64 skip=$((${image_offset}/64)) count=1 &>/dev/null
    local crc_value=$(hexdump -C ${IMAGE_UBOOT_TMP} | grep ^00000000 | cut -d " " -f 7-10 | sed -e 's/\ //g')
    
    dd if=${IMAGE_UBOOT_TMP} of=${local_tmp1} bs=1 count=4 &>/dev/null
    dd if=${IMAGE_UBOOT_TMP} of=${local_tmp2} bs=1 skip=8 seek=4 count=56 &>/dev/null
    cat ${local_tmp1} ${local_tmp2} > ${IMAGE_UBOOT_TMP} 
    crc32 ${IMAGE_UBOOT_TMP} 1>${local_tmp}
    calculated_crc="$(cat ${local_tmp} | awk '{print tolower($0)}')"
    if [ ${crc_value} != ${calculated_crc} ]; then
        rm -fr ${local_tmp1} ${local_tmp2} ${local_tmp} ${IMAGE_UBOOT_TMP}
        return 1
    else
        local body_crc_value=$(dd if=${IMAGE_UBOOT_TMP} bs=1 skip=24 count=4 2>/dev/null | head -c 4 | hexdump -C | grep ^00000000 | cut -d " " -f 3-6 | sed -e 's/\ //g')
        local body_size=$(dd if=${IMAGE_UBOOT_TMP} bs=1 skip=12 count=4 2>/dev/null | head -c 4 | hexdump -C | grep ^00000000 | cut -d " " -f 3-6 | sed -e 's/\ //g')

        rm -fr ${local_tmp1} ${local_tmp2} ${local_tmp} ${IMAGE_UBOOT_TMP}
       
        if [ $((0x${body_size})) -le 0 ] || [ $((0x${body_size})) -ge ${max_image_size} ]; then
            return 1
        fi

        local count_in_64byte=$(($((0x${body_size}))/64))
        local offset_in_64byte=$((${image_offset}/64+1))
        local remain_count_in_byte=$(($((0x${body_size}))-$((${count_in_64byte}*64))))
        local remain_offset_in_byte=$((${image_offset}+64+$((${count_in_64byte}*64))))

        dd if=${UBOOT_DEVICE} of=${local_tmp1} bs=64 skip=${offset_in_64byte} count=${count_in_64byte} &>/dev/null
        dd if=${UBOOT_DEVICE} of=${local_tmp2} bs=1 skip=${remain_offset_in_byte} count=${remain_count_in_byte} &>/dev/null
        cat ${local_tmp1} ${local_tmp2} > ${IMAGE_UBOOT_TMP} 
        crc32 ${IMAGE_UBOOT_TMP} 1>${local_tmp}
        calculated_crc="$(cat ${local_tmp} | awk '{print tolower($0)}')"
        if [ ${body_crc_value} != ${calculated_crc} ]; then
            rm -fr ${local_tmp1} ${local_tmp2} ${local_tmp} ${IMAGE_UBOOT_TMP}
            return 1
        else
            rm -fr ${local_tmp1} ${local_tmp2} ${local_tmp} ${IMAGE_UBOOT_TMP}
            return 0
        fi
    fi
}

help(){
    echo "upgrade_NOR.sh [uboot|force|force uboot]"
    echo "[]: # default to upgrade NOR kernel only"
    echo "[uboot]: # upgrade uboot only "
    echo "[force]: # force to flash NOR kernel only (not version checking)"
    echo "[force uboot]: # force to flash  uboot only (not version checking)"
    exit 1
}

[ $# -gt 2 ] && help
if [ $# -eq 1 ]; then
    if [ "$1" = "uboot" ]; then
	FORCE="no"
	UBOOTUPDATE="yes"
	NORUPDATE="no"
    elif [ "$1" = "force" ]; then
	FORCE=$1
	UBOOTUPDATE="no"
	NORUPDATE="yes"
    else
	help
    fi
fi

if [ $# -eq 2 ]; then
    if [ "$1" != "force" ] || [ "$2" != "uboot" ]; then
	help
    else 
	FORCE=$1
	UBOOTUPDATE="yes"
	NORUPDATE="no"
    fi
fi

debug "UBOOTUPDATE=${UBOOTUPDATE}, NORUPDATE=${NORUPDATE},FORCE=${FORCE}"
if [ "${UBOOTUPDATE}" = "yes" ]; then
	echo "Verifying Uboot...."
	verify_uboot_image ${UBOOT_OFFSET_1} ${MAX_UBOOT_SIZE}
	if [ $? -ne 0 ]; then
	    #copy uboot image from offset_2 to offset_1 since uboot2 must be valid, otherwise bootup will fail
	    debug "Uboot 1 is not valid"    
	    dd if=${UBOOT_DEVICE} of=${IMAGE_UBOOT_TMP} bs=65536 skip=17 count=7
	    if [ $? -eq 0 ]; then
		 dd if=${IMAGE_UBOOT_TMP} of=${UBOOT_DEVICE} bs=65536 seek=9 count=7
		 if [ $? -eq 0 ]; then
		     debug "update Uboot 1 successful"
		 else
		     debug "update Uboot 1 failed"
		 fi
	    else
		debug "copy Uboot 2 failed"
	    fi
	else
	    debug "Uboot image 1 is valid"
	    echo ""
	    debug "Verify Uboot image 2"
	    verify_uboot_image ${UBOOT_OFFSET_2} ${MAX_UBOOT_SIZE}
	    if [ $? -ne 0 ]; then
		debug "uboot 2 is not valid"    
		dd if=${UBOOT_DEVICE} of=${IMAGE_UBOOT_TMP} bs=65536 skip=9 count=7 &>/dev/null
		if [ $? -eq 0 ]; then
		    dd if=${IMAGE_UBOOT_TMP} of=${UBOOT_DEVICE} bs=65536 seek=17 count=7 &>/dev/null
		    if [ $? -eq 0 ]; then
		        debug "update Uboot 2 successful"
		    else
		        debug "update Uboot 2 failed"
		    fi
		else
		    debug "copy Uboot 2 failed"
		fi
	    else
		debug "Uboot image 2 is valid"
	    fi
	fi

	echo "UBoot is valid"

	if [ -f /mnt/moregafw/update/uboot.img ]; then
	    dd if=/mnt/moregafw/update/uboot.img bs=41 skip=1 of=${IMAGE_TMP} 2>/dev/null || { echo "uboot.img error"; exit 1; }
	    debug "Get Uboot update file version number...."
	    get_uimage_vernum ${IMAGE_TMP} ${UBOOT_OFFSET_2} ${MAX_UBOOT_SIZE}
	    if [ $? -eq 0 ]; then
		UBOOT_UPDATE_VERSION=${TMP_VERSION}
	    else
		UBOOT_UPDATE_VERSION=0.0.0
	    fi

	    debug "Get current Uboot version number...."
	    get_uimage_vernum ${UBOOT_DEVICE} ${UBOOT_OFFSET_2} ${MAX_UBOOT_SIZE}
	    if [ $? -eq 0 ]; then
		UBOOT_VERSION=${TMP_VERSION}
	    else
		UBOOT_VERSION=0.0.0
	    fi
	    debug "UBOOT_UPDATE_VERSION=${UBOOT_UPDATE_VERSION},UBOOT_VERSION=${UBOOT_VERSION}"
	    compare_version ${UBOOT_UPDATE_VERSION} ${UBOOT_VERSION}
	    if [ $? -gt 0  ] || [ "${FORCE}" = "force" ]; then
		echo "Update Uboot...."
		dd if=${IMAGE_TMP} of=${IMAGE_UBOOT_TMP} bs=65536 skip=16 count=8
		dd if=${IMAGE_UBOOT_TMP} of=${UBOOT_DEVICE} bs=65536 seek=8 count=8 2>/dev/null
		echo "Done First Uboot Update"
		dd if=${IMAGE_UBOOT_TMP} of=${UBOOT_DEVICE} bs=65536 seek=16 count=8 2>/dev/null
		if [ $? -eq 0 ]; then
		echo "Uboot Updated"
		else
		echo "Uboot Update failed"
	    fi
	    else 
		echo "No necessary to update Uboot."
	    fi
	    rm -rf ${IMAGE_UBOOT_TMP}
	    rm -rf ${IMAGE_TMP}
	else
	    echo "No Uoot update image found"
	fi
fi

if [ "${NORUPDATE}" = "yes" ]; then
	NOR_IMAGE=$(ls /mnt/moregafw/update/supertube01nor_v*)
	if [ -f ${NOR_IMAGE} ]; then
	    dd if=${NOR_IMAGE} bs=41 skip=1 of=${IMAGE_TMP} 2>/dev/null || { echo "NOR Kernel Image error"; exit 1; } 
	    debug "Get NOR Kernel update file version number...."
	    get_uimage_vernum ${IMAGE_TMP} 0 ${MAX_NORKERNEL_SIZE}
	    if [ $? -eq 0 ]; then
		NOR_UPDATE_VERSION=${TMP_VERSION}
	    else
		NOR_UPDATE_VERSION=0.0.0
	    fi

	    debug "Get current NOR Kernel version number...."
	    get_uimage_vernum ${NOR_KERNEL_DEVICE} 0 ${MAX_NORKERNEL_SIZE}
	    if [ $? -eq 0 ]; then
		NOR_VERSION=${TMP_VERSION}
	    else
		NOR_VERSION=0.0.0
	    fi
	    debug "NOR_UPDATE_VERSION=${NOR_UPDATE_VERSION},NOR_VERSION=${NOR_VERSION}"
	    compare_version ${NOR_UPDATE_VERSION} ${NOR_VERSION}
	    if [ $? -gt 0  ] || [ "${FORCE}" = "force" ]; then
		echo "Update NOR Kernel...."
		dd if=${IMAGE_TMP} of=${NOR_KERNEL_DEVICE} 2>/dev/null
		if [ $? -eq 0 ]; then
		    echo "NOR Kernel Updated"
		else
		    echo "NOR Kernel Update failed"
		fi
	    else
		echo "No necessary to update NOR Kernel."
	    fi
	    rm -rf ${IMAGE_TMP}
	else
	    echo "No NOR update image found"
	fi
fi
rm -rf ${IMAGE_TMP}
rm -rf ${IMAGE_UBOOT_TMP}
exit 0
