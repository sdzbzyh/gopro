#!/bin/sh
#****************************************************************************

#  Copyright(c) 2014 by Morega Systems Inc. ALL RIGHTS RESERVED.

#  This Information is proprietary to Morega Systems Inc., Toronto, Ontario
#  (Morega) and MAY NOT be copied by any method or incorporated into
#  another program without the express written consent of Morega. This
#  Information or any portion thereof remains the property of Morega. The
#  Information contained herein is believed to be accurate and Morega
#  assumes no responsibility or liability for its use in any way and conveys
#  no license or title under any patent or copyright and makes no
#  representation or warranty that this Information is free from patent or
#  copyright infringement.

#****************************************************************************

NET_STATUS="no"
CARRIER_STATUS=`cat /sys/class/net/wlan0/carrier 2>/dev/null`
if [ "${CARRIER_STATUS}" = "1" ]; then
	IP_STATUS=`ifconfig | grep wlan0 -A 1 | grep -w inet`
	if [ "${IP_STATUS}" ]; then
	    NET_STATUS="yes"
	fi
fi
#echo "is_wifi_connected.sh returns: ${NET_STATUS}"
echo ${NET_STATUS}

