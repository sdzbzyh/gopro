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
FW_TOTAL_SIZE=0 #in sectors
IMG_DEVICE=/dev/sda
TMP_ROOTFS=/tmp/rootfs.squash
TMP_MOREGSFW=/tmp/moregafw.tar
MAXIMUM_SIZE=167772160
BAD_BLOCK_LOG=/tmp/badblocks.log
DEBUG_LOG=/system/1210sheppard_debug.log
VERBOSE=0

debug()
{
    if [ ${VERBOSE} -eq 1 ]; then
	echo "CHECK_FW: $@" | tee -a ${DEBUG_LOG}
    else
	echo "$@"
    fi
}

. /home/tools/repair_badblocks.sh

check_firmware()
{
local head_tail_size=60
local name_size=22
local head_size=26
local tail_size=34
local fw_offset=$1
local moregafw_offset=0
local firmware_name_size=50

    local kernel_size=$(dd if=${IMG_DEVICE} skip=$((${fw_offset})) count=1 2>/dev/null | tail -c +$((${name_size}+1)) | head -c 4 | hexdump -C | grep ^00000000 | cut -d " " -f 3-6 | sed -e 's/\ //g')
    printf "%d\n" 0x${kernel_size} > /dev/null || { debug  "Bad fw image:Error 0"; return 1; }
    [ $((0x${kernel_size})) -eq 0 ] && { debug  "kernel size is 0"; return 1; }
    kernel_size=$((0x${kernel_size}+${head_tail_size}))
    [ ${kernel_size} -gt ${MAXIMUM_SIZE} ] && { debug  "kernel size is over 160M"; return 1; }
    local rootfs_name=$(dd if=${IMG_DEVICE} skip=$((${fw_offset}+${kernel_size}/512)) count=2 2>/dev/null | tail -c +$((${kernel_size}%512+1)) | head -c ${name_size} | strings)
    [ "${rootfs_name}" = "rootfs" ] || { debug  "can't find rootfs"; return 1; }
    local rootfs_size=$(dd if=${IMG_DEVICE} skip=$((${fw_offset}+${kernel_size}/512)) count=2 2>/dev/null | tail -c +$((${name_size}+${kernel_size}%512 +1)) | head -c 4 | hexdump -C | grep ^00000000 | cut -d " " -f 3-6 | sed -e 's/\ //g')
    printf "%d\n" 0x${rootfs_size} > /dev/null || { debug  "Bad fw image:Error 1"; return 1; }
    [ $((0x${rootfs_size})) -eq 0 ] && { debug  "rootfs size is 0"; return 1; }
    rootfs_size=$((0x${rootfs_size}+${head_tail_size}))
    [ ${rootfs_size} -gt ${MAXIMUM_SIZE} ] && { debug  "rootfs size is over 160M"; return 1; }
    moregafw_offset=$((${kernel_size}+${rootfs_size}))
    [ ${moregafw_offset} -gt ${MAXIMUM_SIZE} ] && { debug  "size is wrong"; return 1; }

    local moregafw_name=$(dd if=${IMG_DEVICE} skip=$((${fw_offset}+${moregafw_offset}/512)) count=2 2>/dev/null | tail -c +$((${moregafw_offset}%512+1)) | head -c ${name_size} | strings)
    [ "${moregafw_name}" = "moregafw_tar" ] || { debug  "can't find moregfw"; return 1; }
    local moregafw_size=$(dd if=${IMG_DEVICE} skip=$((${fw_offset}+${moregafw_offset}/512)) count=2 2>/dev/null | tail -c +$((${name_size}+${moregafw_offset}%512 +1)) | head -c 4 | hexdump -C | grep ^00000000 | cut -d " " -f 3-6 | sed -e 's/\ //g')
    printf "%d\n" 0x${moregafw_size} > /dev/null || { debug  "Bad fw image:Error 2"; return 1; }
    [ $((0x${moregafw_size})) -eq 0 ] && { debug  "moregafw size is 0"; return 1; }
    moregafw_size=$((0x${moregafw_size}+${head_tail_size}))
    [ ${moregafw_size} -gt ${MAXIMUM_SIZE} ] && { debug  "moregafw size is over 160M"; return 1; }
    
    local firmware_size=$((${kernel_size}+${rootfs_size}+${moregafw_size}))
    [ ${firmware_size} -gt ${MAXIMUM_SIZE} ] && { debug  "Firmware size is over 160M"; return 1; }

    printf "firmware_size=%d(0x%x)\n" ${firmware_size} ${firmware_size} || { debug  "Bad firmware size"; return 1; }
    debug "firmware_size=${firmware_size}"
    local firmware_name=$(dd if=${IMG_DEVICE} skip=$((${fw_offset}+${firmware_size}/512)) count=2 2>/dev/null | tail -c +$((${firmware_size}%512+2)) | head -c $((${firmware_name_size}-2)))
    debug  "firmware_name:${firmware_name}"
    echo  "${firmware_name}" | grep "^supertube[0-9][0-9]_vST1.[0-9][0-9].[0-9][0-9].[0-9][0-9].[p0-9][0-9]" | grep ".svn" > /dev/null || { debug  "wrong firmware name"; return 1; }

     local firmware_md5=$(dd if=${IMG_DEVICE} skip=$((${fw_offset}+(${firmware_size}+${firmware_name_size})/512)) count=2 2>/dev/null | tail -c +$(( (${firmware_size}+${firmware_name_size}+1)%512)) | head -c 32)
    debug  "firmware_md5=${firmware_md5}"
    [ ${#firmware_md5} -ne 32 ] && { debug  "wrong firmware MD5 size"; return 1; }

    local firmware_md5_cal=$(dd if=${IMG_DEVICE} skip=$((${fw_offset})) count=$(((${firmware_size})/512+1)) 2>/dev/null | head -c $((${firmware_size}+${firmware_name_size})) | md5sum | cut -c 1-32)
    debug  "firmware_md5_cal=${firmware_md5_cal}"
    [ "${firmware_md5}" = "${firmware_md5_cal}" ] || { debug  "Firmware MD5 verication failed."; return 1; }
    FW_TOTAL_SIZE=$(( (${firmware_size}+${firmware_name_size})/512+2 ))
    debug  "firmware starting from sector ${fw_offset} verified. Firmware size (in sectors): ${FW_TOTAL_SIZE}"
    return 0
}


[ -f ${DEBUG_LOG} ] && VERBOSE=1
MODE=verify
[ $# -eq 1 ] && MODE=$1
if [ "${MODE}" = "1" ]; then
    debug "Check the 1st Firmware..."
    check_firmware  ${IMG_OFFSET1} || { debug "Result: Failed"; exit 1; }
    debug "Result: Passed"
    exit 0
elif [ "${MODE}" = "2" ]; then
    debug "Check the 2nd Firmware..."
    check_firmware  ${IMG_OFFSET2} || { debug "Result: Failed"; exit 1; }
    debug "Result: Passed"
    exit 0
elif [ "${MODE}" = "verify" ]; then
    FW1_OK=1;FW2_OK=1; #default not OK
    check_firmware  ${IMG_OFFSET1} && FW1_OK=0
    check_firmware  ${IMG_OFFSET2} && FW2_OK=0
    if [ ${FW1_OK} -eq 0 ] && [ ${FW2_OK} -eq 1 ]; then
        debug "Bad Image found in Second Image,copy firmware from the First to the Second..."
	debug "scan/repair bad blocks..."
	scan_badblocks ${IMG_DEVICE} $((${IMG_OFFSET2}/2+${FW_TOTAL_SIZE}/2+16)) $((${IMG_OFFSET2}/2)) ${BAD_BLOCK_LOG} || repair_badblocks ${IMG_DEVICE} ${BAD_BLOCK_LOG}
        dd if=${IMG_DEVICE} of=${IMG_DEVICE} skip=${IMG_OFFSET1} seek=${IMG_OFFSET2} count=$((${FW_TOTAL_SIZE}))  2>/dev/null || { debug "Firmware copy error."; exit 1; }
        debug "Firmware copy finished"
    elif [ ${FW1_OK} -eq 1 ] && [ ${FW2_OK} -eq 0 ]; then
        debug "Bad Image found in First Image,copy firmware from the Second to the First..."
	debug "scan/repair bad blocks..."
	scan_badblocks ${IMG_DEVICE} $((${IMG_OFFSET1}/2+${FW_TOTAL_SIZE}/2+16)) $((${IMG_OFFSET1}/2)) ${BAD_BLOCK_LOG} || repair_badblocks ${IMG_DEVICE} ${BAD_BLOCK_LOG}
        dd if=${IMG_DEVICE} of=${IMG_DEVICE} skip=${IMG_OFFSET2} seek=${IMG_OFFSET1} count=$((${FW_TOTAL_SIZE}))  2>/dev/null || { debug "Firmware copy error."; exit 1; }
        debug "Firmware copy finished"
    elif [ ${FW1_OK} -eq 0 ] && [ ${FW2_OK} -eq 0 ]; then
        debug "Both firmware Images verified."
	exit 0
    else
        debug "Both firmware Images failed."
	exit 1
    fi
else 
    echo "Usage: $0 [1]|[2] #check 1st,2nd or verify 2 Firmware Images"
    exit 1
fi
