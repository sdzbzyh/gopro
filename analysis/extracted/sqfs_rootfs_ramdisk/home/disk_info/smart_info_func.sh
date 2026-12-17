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
check_smart()
{
local device=$1
    command -v smartctl >/dev/null || return 1
    smartctl -i ${device} | grep "^SMART support is: Enabled" &>/dev/null && return 0
    smartctl -i ${device} | grep "^SMART support is: Available" &>/dev/null || return 1
    smartctl -s on ${device} &>/dev/null
    smartctl -i ${device} | grep "^SMART support is: Enabled" &>/dev/null || return 1
    return 0
}

get_disk_temp()
{
    local device=$1
    local hdd_temp=""
    check_smart $device || return 1
    hdd_temp=$(smartctl -A $device | grep "^194 Temperature_Celsius" | awk '{print $10}')
    if [ "${hdd_temp}" -eq "${hdd_temp}" ] &>/dev/null; then
	echo "${hdd_temp}"
	return 0
    else
	return 1
    fi
}
