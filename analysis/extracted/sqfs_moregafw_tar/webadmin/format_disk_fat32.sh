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
usage="usage:  $(basename "$0") dev -- Formats specified disk to MBR and fat32."

if [ $# -ne 1 ]; then
  extdisk="/dev/sdb"
  echo "Two partions will be created on: $extdisk"
else
  extdisk=$1
  echo "One partion will be created on: $extdisk"
fi

umount ${extdisk}1 2>/dev/null
umount ${extdisk}2 2>/dev/null
parted -s $extdisk mklabel msdos
if [ $# -ne 1 ]; then
   parted -s $extdisk mkpart primary fat32 1 10MiB
   mkfs.vfat -n MSDOS ${extdisk}1
   parted -s $extdisk mkpart logical fat32 10MiB 100%
   mkfs.vfat -n MSDOS ${extdisk}2
else
   parted -s $extdisk mkpart primary fat32 1 100%
   mkfs.vfat -n MSDOS ${extdisk}1
fi
