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
#SAVEIFS=$IFS
#IFS=$(echo -en "\n\b")
#set -x
debug=$#
wifiInfo=$(mktemp /tmp/wifilist.XXXXXX)
/home/wifi/wifi_list_ssid.sh > ${wifiInfo}
ListWifiError='0'

errormsg=`cat ${wifiInfo} | grep "BSSID \/ Frequency / Signale level / Security / SSID / Flags"`
if [ $? == 0 ]; then                                     
    ListWifiError="1"                                        
fi

if [ "1" == "$ListWifiError" ]; then
  #wifiInfo=`echo "$wifiInfo" | grep "ESS"`
  #wifiInfo=`echo "$wifiInfo" | sed -e "s/\s\+/ /g"`
  #wifiInfo=`echo "$wifiInfo" | awk '{print $1,$3,$4,$5}'`
  cat ${wifiInfo} | grep "ESS" | cut -d$'\t' -f1,3,4,5 | sed -e 1,2d -e 's/ Remembered//g' | while IFS=$'\t' read add sigLevel security ssid; do
    pass=`echo $security | grep WPA`
    if [ $? == 0 ]; then
      encrypted="yes"
    else
      encrypted="no"
    fi
    if [ $debug == 0 ]; then
      echo "$add"
      echo "$ssid"
      echo "$encrypted"
      echo "$sigLevel"
      echo "$security"
    else
      echo "$add $ssid $encrypted $sigLevel $security"
    fi
  done
fi
rm -rf $wifiInfo
#set +x
#IFS=$SAVEIFS
