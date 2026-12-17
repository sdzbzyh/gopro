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

usage="usage:  $(basename "$0") NetworkSSID [password] -- connects to wireless network with specified SSID and specified password."
if [[ $# -ne 1 && $# -ne 2 ]]; then
  echo "$usage"
  exit 2
fi

wap=`ifconfig | grep "ap0" |  wc -l`
#disable turning off AP, change 9 to 1 to enable it 
if [ "9" = $wap ]; then
    /root/webadmin/wifi_AP.sh off
fi
 
wlan=`ifconfig | grep "wlan0" | wc -l`
if [ "0" = $wlan ]; then
  /root/webadmin/set_wireless_radio.sh on 
fi
 
wif="wlan0"
connectCmd="/home/wifi/wifi_connect.sh -c --ssid \"$1\" --config \"IP=dhcp\""
passwdCmd="/home/wifi/wifi_connect.sh -c --ssid \"$1\" --key \"$2\" --config \"IP=dhcp\""

BASEDIR=$(dirname $0)
. "$BASEDIR/util.sh"

case $# in
  1) 
      #echo "1"
      exitIfError $connectCmd
      ;;
  2) 
      #echo "2"
      exitIfError $passwdCmd
      ;;
  *) 
      echo "$usage"
      exit 2
      ;;
esac

$BASEDIR/get_current_wireless_network_address.sh
