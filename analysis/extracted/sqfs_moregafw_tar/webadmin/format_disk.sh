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
readmeFile="README.TXT"
markerFile="expansion.marker"
fat32LabelStr="\"Information_DO_NOT_DELETE-ReferREADME\""

usage="usage:  $(basename "$0") dev -- Formats specified disk."
if [ $# -ne 1 ]; then
  echo "$usage"
  exit 2
fi 

BASEDIR=$(dirname $0)
. "$BASEDIR/util.sh"

createFile()
{
  mountPath="/mnt/exttmpfs/media$1/"
  exitIfError mkdir -p $mountPath 
  exitIfError mount $1 $mountPath 
  if [ $2 = "README.TXT" ]; then
    exitIfError cp $BASEDIR/$2 $mountPath$2
    exitIfError fatattr +r $mountPath$2
  else
    exitIfError touch $mountPath$2
    exitIfError chmod 444 $mountPath$2
  fi
  #ls -l $mountPath$2
  exitIfError umount -fl $mountPath  
  exitIfError udevadm trigger --sysname-match=`basename $1` --action=add   
}

internalDevice=`isInternal $1`
#internalDevice="false"
retValue="external"
case $internalDevice in
  "true") 
      #echo "internal"
      retValue="internal"
      if [ -n "$SCRIPT_ROOT_DIR" ];then 
         current_root="$SCRIPT_ROOT_DIR"
      else
         current_root=""
      fi

      exitIfError "rm -rf $current_root/system/data/*"
      exitIfError "rm -rf $current_root/system/tasks/*"
      ;;
  "false") 
      #echo "external"
      exitIfError "$BASEDIR/unmount_disk.sh $1 toBeFormatted"

      exitIfError "parted -s $1 mklabel gpt"
      exitIfError "parted -s $1 mkpart primary fat32 1 10MiB"
      exitIfError "parted -s $1 mkpart logical ext4 10MiB 100%"

      device=${1}1
      exitIfError "mkfs.vfat -n $fat32LabelStr $device" 
      createFile $device $readmeFile

      device=${1}2
      exitIfError "mkfs.ext4 $device"
      createFile $device $markerFile
      sleep 3
      ;;
  *) 
      echo "$usage"
      ;;
esac

echo $retValue
exit 0
