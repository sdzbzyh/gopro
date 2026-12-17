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
MRGLOG=/system/1210sheppard_debug.log
WPACLI='/usr/sbin/wpa_cli'
IFNAME=""

wifi_iw_scan_list()
{
    [ "$IFNAME" == "" ] && return 1
    echo "wifi_iw_scan_list(): ifname=${IFNAME}...."
	i=5
	while [ ! $i = 0 ]; do
	iw ${IFNAME} scan > /tmp/wifi_${IFNAME}_list.raw
	if [ $? = 0 ]; then
          cat /tmp/wifi_${IFNAME}_list.raw | awk -f /home/wifi/parse.awk  > /tmp/wifi_${IFNAME}_list.tmp
          break
        else
          echo "i=$i, $(date) wifi busy " >> $MRGLOG
          i=$(( i-1 ))
         sleep 1
        fi
      done

    #log scanned ssid  
    echo "i=$i, $(date), wifi scanning result..." >> $MRGLOG
    echo $(ls -l /tmp/wifi_${IFNAME}_list.tmp) >> $MRGLOG
    cat /tmp/wifi_${IFNAME}_list.tmp >> $MRGLOG
    echo "wifi scanning result end." >> $MRGLOG
 
    local wifi_name=""
    ${WPACLI} -i $IFNAME list_networks | sed '1,2d' | cut -f 2 |
    while read wifi_name
    do
	if [ $? -eq 0 ]; then
	    sed "/\"${wifi_name}\"/s/$/ Remembered/" -i /tmp/wifi_${IFNAME}_list.tmp
	else
	    echo "Not in range, ${wifi_name} Remembered" >> /tmp/wifi_${IFNAME}_list.tmp
	fi
    done
    echo "BSSID / Frequency / Signale level / Security / SSID / Flags"
    cat /tmp/wifi_${IFNAME}_list.tmp
    return 0
}

IFNAME=`ifconfig | grep -E 'ap0|wlan0' | cut -d' ' -f 1 | head -1`
if [ "$IFNAME" == "" ]; then
  echo "no wifi interface found"
  exit 0
fi

iface=`/bin/ps -e | /bin/grep -w "wpa_supplicant" | grep "$IFNAME"`
if [ "$iface" == "" ]; then
    echo "WiFi interface $IFNAME is not ready."
    exit 0
fi

#echo "iface="$iface
i=0
while [ 1 ]
do
    supplicant=`$WPACLI -i $IFNAME ping | grep "PONG" | sed 's/ *//g'`
    if [ "$supplicant" == "PONG" ]; then
        break
    fi
    if [ $i -gt 5 ]; then
        echo "wpa supplicant has no response."
        exit 0
    fi
    i=$((i + 1))
	/bin/sleep 1
done

wifi_iw_scan_list
echo ""
