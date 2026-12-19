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

#self locking to wait for resource
local i=15 #wait Max. 15 seconds
local a=""
local b=2

while [ $b -gt 1 ] && [ $i -gt 0 ];
do
  #echo "wait for resource... $i"
  a=$(pidof 'wifi_list_ssid.sh')
  b=$(echo $a | wc -w)
  i=$((i-1))
  sleep 1
done

#check wifi status
WIFI_ORG='ON'
wifi_is_off=`ifconfig | grep -E "wlan0|ap0" | wc -l`
if [ "0" = "$wifi_is_off" ]; then
  #echo "wifi is off now, turn it on"
  WIFI_ORG='OFF'
  /home/wifi/wifi_connect.sh -m on > /dev/null
  sleep 3
fi
/home/wifi/wifi_scan.sh

if [ "$WIFI_ORG" == "OFF" ]; then  
  #echo "wifi was orginal off,  should be off"
  /home/wifi/wifi_connect.sh -m off  > /dev/null
fi
echo ""
