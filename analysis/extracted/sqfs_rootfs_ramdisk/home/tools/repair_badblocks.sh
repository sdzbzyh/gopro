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

scan_badblocks()
{
    local hdd_device=$1
    local end_block=$2
    local start_block=$3
    local log_of_badblocks=$4

    rm -rf ${log_of_badblocks}
    badblocks -sv ${hdd_device} ${end_block} ${start_block} -o ${log_of_badblocks} || { debug "Wrong parameters"; return 0; }
    [ -f ${log_of_badblocks} ] || { debug "No badblocks found"; return 0; }
    [ $(ls ${log_of_badblocks} -l | awk '{print $5}') -eq 0 ] && { debug "No badblocks found"; return 0; }
    debug "Found badblocks"
    return 1
}

repair_badblocks()
{
    local hdd_device=$1
    local log_of_badblocks=$2
    local bad_block=0
    local num=0

    [ -f ${log_of_badblocks} ] || { debug "No badblocks found"; return 0; }
    [ $(ls ${log_of_badblocks} -l | awk '{print $5}') -eq 0 ] && { debug "No badblocks found"; return 0; }
    for num in `cat ${log_of_badblocks}`; do
	debug "reallocated block: ${num}"
	printf "%d" ${num}
	if [ $? -eq 0 ]; then
	    bad_block=$((${num}*2))
	    hdparm --yes-i-know-what-i-am-doing --write-sector  ${bad_block} ${hdd_device}
	    bad_block=$((${num}*2+1))
	    hdparm --yes-i-know-what-i-am-doing --write-sector  ${bad_block} ${hdd_device}
	else
	    debug "bad block number: ${num}"
        fi
    done
    return 0
}


