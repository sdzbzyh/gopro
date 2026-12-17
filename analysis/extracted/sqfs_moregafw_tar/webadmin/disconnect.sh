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
#set -x
usage="usage:  $(basename "$0") -- disconnect connection to a wireless network, if there is one connected (wlan0 interface only)."
if [[ $# -ne 0 ]]; then
  echo "$usage"
  exit 2
fi

WIFI_DEVICE=wlan0
WPA_CLIENT_CMD="wpa_cli -i ${WIFI_DEVICE}"

BASEDIR=$(dirname $0)
. "$BASEDIR/util.sh"

status=$(${WPA_CLIENT_CMD} status )
state=$(echo "$status" | grep "wpa_state=COMPLETED")
station=$(echo "$status" | grep "mode=station")
if [[ -n "$station" && -n "$state" ]]; then
        echo "OK"
	${WPA_CLIENT_CMD} disconnect > /dev/null
	ifconfig ${WIFI_DEVICE} 0.0.0.0  #reset the IP
fi
exit 0
