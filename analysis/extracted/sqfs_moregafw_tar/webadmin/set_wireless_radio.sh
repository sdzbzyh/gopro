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
usage="usage:  $(basename "$0") [on|off] -- Turns wireless radio on or off."

if [ $# -ne 1 ]; then
  echo "$usage"
  exit 2
fi

case $1 in
  "on")
      #echo "on"
      cmnd="/home/wifi/wifi_connect.sh -m $1"
      ;;
  "off")
      #echo "off"
      cmnd="/home/wifi/wifi_connect.sh -m $1"
      ;;
  *)
      echo "$usage"
      exit 2
      ;;
esac

BASEDIR=$(dirname $0)
. "$BASEDIR/util.sh"

exitIfError "$cmnd"
echo "OK"
