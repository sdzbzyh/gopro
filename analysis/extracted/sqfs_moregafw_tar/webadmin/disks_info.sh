#!/bin/sh
##############################################################################
#    Copyright(c) 2014 by Morega Systems Inc. ALL RIGHTS RESERVED.
#    This Information is proprietary to Morega Systems Inc., Toronto,
#    Ontario (Morega) and MAY NOT be copied by any method or incorporated into
#    another program without the express written consent of Morega. This
#    Information or any portion thereof remains the property of Morega. The
#    Information contained herein is believed to be accurate and Morega
#    assumes no responsibility or liability for its use in any way and conveys
#    no license or title under any patent or copyright and makes no
#    representation or warranty that this Information is free from patent or
#    copyright infringement.
##############################################################################
BASEDIR=$(dirname $0)
. "$BASEDIR/util.sh"

df -P | awk '! /^Filesystem/ {print $1,$2,$4,$6}' |
while read fs size available MountedOn; do
    isDev=`echo "$fs" | egrep "/dev/sd|/dev/mmc" | head -1`
    if [ $fs = "/dev/sda1" -a $MountedOn != "/mnt/extmnt" ]; then
       #echo "-----ignore duplicated: $fs---$MountedOn"
       continue
    fi 

    #if [ -n "$isDev" ] || [ $MountedOn = "/" ]; then
    if [ -n "$isDev" ]; then

      dev_info=$(udevadm info --query=property --name=$fs)

      is_internal=`isInternal $fs`

      type=$(echo "$dev_info" | awk -F'=' '/^ID_FS_TYPE=/ {print $2}')

      uuid=$(echo "$dev_info" | awk -F'=' '/^ID_FS_UUID=/ {print $2}')

      echo "$uuid $fs $MountedOn $is_internal $type $size $available"
    else
       #echo "-----ignore annoying minor device:  $fs---$MountedOn"
       continue
    fi
done
