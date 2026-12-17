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

wifiInfo=`/home/wifi/wifi_connect.sh -s`
wifiInfo=`echo "$wifiInfo" | grep "bssid"`
#echo "---$wifiInfo"
#echo 1===================
wifiInfo=`echo "$wifiInfo" | sed -r 's/ +bssid=(.*)$/\1/g'`
echo "$wifiInfo"

