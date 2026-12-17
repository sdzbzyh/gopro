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
usage="usage:  $(basename "$0") dev [toBeFormatted]-- Unmount all partitions of dev, and eject the drive if second argumemnt doesn't present."
if [ $# -ne 1 -a $# -ne 2 ]; then
  echo "$usage"
  exit 2
fi

disk=$1
BASEDIR=$(dirname $0)
. "$BASEDIR/util.sh"

internalDevice=`isInternal $1`

#type="external"
case $internalDevice in
  "true")
      echo "Fail: could not umount internal drive: $disk"
      exit 2
      ;;
  "false")
      df -P | awk '! /^Filesystem/ {print $1}' |
      while read fs; do
        if [ "${fs#*$disk}" != "$fs" ]; then
          #echo "$fs---------------"
          exitIfError "umount -fl $fs"
        fi 
      done
      #fix Bug 15240
      if [ $# -eq 1 ]; then
        dev=${disk#*dev/}
        exitIfError "echo 1 > /sys/block/$dev/device/delete"
      fi
      echo "OK"
      ;;
  *)
      echo "$usage"
      ;;
esac
exit 0
