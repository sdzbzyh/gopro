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

FW1_START_SECTOR=0x1000 #in sectors
FW2_START_SECTOR=0x52000 #in sectors
FW_TOTAL_SIZE=0x50000 #in sectors
DEBUG_LOG=/system/1210sheppard_debug.log
BLOCK_SIZE=1024
BAD_BLOCK_LOG=/tmp/badblocks.log
VERBOSE=0
VERIFY="no"

debug()
{
    if [ ${VERBOSE} -eq 1 ]; then
	echo "PG_FW: $@" | tee -a ${DEBUG_LOG}
    else
	echo "$@"
    fi
}


program_fw_hdd()
{
    #[ -d /sys/devices/platform/xcode-ahci-host0/ata1/host0/target*/*/block/sda ] || { debug "hdd_device not available"; return 1; }
    local hdd_device=/dev/disk4
    local fw_start_sect=$1 #in sectors
    local num=0

    debug "program firmware:${FIRMWARE}"
    echo dd if=${FIRMWARE} of=${hdd_device} seek=$((${fw_start_sect})) count=$((${FIRMWARE_SIZE}/512))
    dd if=${FIRMWARE} of=${hdd_device} seek=$((${fw_start_sect})) count=$((${FIRMWARE_SIZE}/512)) > /dev/null 2>&1 || { debug "Firmware program error."; return 1; }
    debug "Firmware programmed"

    debug "verify firmware in HDD"
    num=0
    local size=0
    local verify_result=0
    while [ ${num} -lt ${FW_BLK_SIZE} ]; do
        dd if=${hdd_device} of=${TMP_VERIFY_FILE} skip=$((${fw_start_sect}+${num}*${BLOCK_SIZE}/512)) count=$((${BLOCK_SIZE}/512)) > /dev/null 2>&1  || { debug "error4 in verifying fw"; }
	dd if=${FIRMWARE} of=${TMP_ORG_FILE} skip=$((${num}*${BLOCK_SIZE}/512)) count=$((${BLOCK_SIZE}/512)) > /dev/null 2>&1 || { debug "error5 in verifying fw"; }
	size=$(ls -l ${TMP_ORG_FILE} | awk '{printf "%d",$5}')
        if [ ${size} -lt ${BLOCK_SIZE} ]; then
	    dd if=${TMP_VERIFY_FILE} bs=1 skip=${size} count=${PADDING_SIZE} >> ${TMP_ORG_FILE} 2>/dev/null || { verify_result=1; break; }
        fi
        diff ${TMP_VERIFY_FILE} ${TMP_ORG_FILE} || { verify_result=1; break; }
	num=$((num+1))
    done
    if [ ${verify_result} -ne 0 ]; then
        debug "verification fw in HDD failed"
        return 1
    else
        debug "verified"
        debug "program fw in HDD finished"
    fi
    return 0
}

verify_firmware()
{
    [ $# -ne 2 ] && return 1
    local kernel_image=$1
    local verified_image=$2
    debug "Verifying kernel image: ${kernel_image} ${verified_image}..."
    dd if=${kernel_image} of=${verified_image} bs=41 skip=1
    [ -f ${kernel_image} ] || { echo "file not ready:Error 0"; return 1; }
    [ -f ${verified_image} ] || { echo "file not ready:Error 1"; return 1; }
    local file_size=$(dd if=${kernel_image} bs=1 skip=33 count=4 2>/dev/null | hexdump -C | grep ^00000000  | sed -e 's/\ //g' | cut -c 9-16)
    printf "%d\n" 0x${file_size} > /dev/null || { echo "Bad file size:Error 2"; return 1; }
    echo "file_size=0x${file_size}"
    local crc_32=$(dd if=${kernel_image} bs=1 skip=37 count=4 2>/dev/null | hexdump -C | grep ^00000000  | sed -e 's/\ //g' | cut -c 9-16)
    echo "file_crc32=0x${crc_32}"
    printf "%d\n" 0x${crc_32} > /dev/null || { echo "Bad file crc32:Error 3"; return 1; }
    local img_size=$(ls -l ${kernel_image} | awk '{print $5-37}')
    echo "img_size=${img_size}"
    [ $((0x${file_size})) -ne ${img_size} ] && { echo "Bad image size:Error 4"; return 1; }
    local img_crc32=$(crc32 ${verified_image})
    echo "img_crc32=0x${img_crc32}"
    [ $((0x${crc_32})) -ne $((0x${img_crc32})) ] && { echo "Bad image crc32:Error 5"; return 1; }
    echo "Image verified."
    return 0
}

help(){
    echo "program_firmware.sh <firmware_name> [verify]"
    echo "<firmware_name>: program firmware without verifying"
    echo "<firmware_name> [verify]: verify firmware before programming"
    exit 1
}

[ -f ${DEBUG_LOG} ] && VERBOSE=1
if [ $# -eq 1 ]; then
    [ -f "$1" ] || { debug "can't find file $1"; exit 1; }
elif [ $# -eq 2 ]; then
    if [ "$2" = "verify" ]; then
	VERIFY="yes"
    else
	help
    fi
    [ -f "$1" ] || { debug "can't find file $1"; exit 1; }
else
    help
fi

if [ "${VERIFY}" = "yes" ]; then
    TMP_FIRMWARE=$(mktemp /tmp/$(basename $1).XXXXXX)
    verify_firmware $1 ${TMP_FIRMWARE} || { debug "$1 verification failed"; rm -rf ${TMP_FIRMWARE}; exit 1; }
    FIRMWARE=${TMP_FIRMWARE}
else
    FIRMWARE=$1
fi

BLOCK_SIZE=65536 #64K
FIRMWARE_SIZE=$(ls -l ${FIRMWARE}  | awk '{printf "%d",$5}')
FW_BLK_SIZE=$(ls -l ${FIRMWARE}  | awk -v blk_var=${BLOCK_SIZE} '{printf "%d",($5+blk_var-1)/blk_var}')
PADDING_SIZE=$((${FW_BLK_SIZE}*${BLOCK_SIZE}-${FIRMWARE_SIZE}))
debug "FIRMWARE_SIZE:${FIRMWARE_SIZE}, FL_BLK_SIZE:${FW_BLK_SIZE}, PADDING_SIZE:${PADDING_SIZE}"
FIRMWARE_SIZE=$(ls -l ${FIRMWARE}  | awk -v blk_var=${PADDING_SIZE}  '{printf "%d",($5+blk_var)}')
debug "FIRMWARE_SIZE(after padding):${FIRMWARE_SIZE}"
TMP_FILE=/tmp/fwtmp0783_
rm -rf ${TMP_FILE}*.*
TMP_VERIFY_FILE=$(mktemp ${TMP_FILE}verifyfw.XXXXXX)
TMP_ORG_FILE=$(mktemp ${TMP_FILE}org.XXXXXX)
debug "scan/repair bad blocks..."
#scan_badblocks /dev/disk4 $((${FW1_START_SECTOR}/2+${FIRMWARE_SIZE}/${BLOCK_SIZE}+16)) 0 ${BAD_BLOCK_LOG} || repair_badblocks /dev/sda ${BAD_BLOCK_LOG}
#scan_badblocks /dev/sda $((${FW2_START_SECTOR}/2+${FIRMWARE_SIZE}/${BLOCK_SIZE}+16)) $((${FW2_START_SECTOR}/2)) ${BAD_BLOCK_LOG} || repair_badblocks /dev/sda ${BAD_BLOCK_LOG}
debug "program fw1 in HDD..."
program_fw_hdd ${FW1_START_SECTOR}
debug "program fw2 in HDD..."
#program_fw_hdd ${FW2_START_SECTOR}
rm -rf ${TMP_FILE}*.*
[ "${VERIFY}" = "yes" ] && rm -rf ${TMP_FIRMWARE}

