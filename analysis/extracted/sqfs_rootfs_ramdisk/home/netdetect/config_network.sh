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

NETWORK_CONN_CONFIG=/system/configs/network_connection.config
FORCE_WIFI_ON=/root/force_wifi_on

help()
{
    echo "usage: config_network.sh <get|set> [auto|eth0|wifi]"
}

[ $# -lt 1 ] && { help; exit 1; }

if [ "$1" = "set" ] && [ $# -lt 2 ]; then
    help
    exit 1
fi

if [ "$1" = "set" ]; then
    if [ "$2" = "auto" ] || [ "$2" = "eth0" ] || [ "$2" = "wifi" ]; then
	echo "$2" > ${NETWORK_CONN_CONFIG}
	rm -rf ${FORCE_WIFI_ON}
    elif [ "$2" = "all" ]; then
	echo "auto" > ${NETWORK_CONN_CONFIG}
	touch ${FORCE_WIFI_ON}
    else
        help
        exit 1
    fi
elif [ "$1" = "get" ]; then
    if [ -e ${NETWORK_CONN_CONFIG} ]; then
	mode=$(cat ${NETWORK_CONN_CONFIG} | head -1)
	[ -n "${mode}" ] || mode=auto
        if [ "${mode}" != "auto" ] && [ "${mode}" != "eth0" ] && [ "${mode}" != "wifi" ]; then
	    mode=auto
        fi
    else 
	mode=auto
    fi
    if [ -e ${FORCE_WIFI_ON} ] && [ "${mode}" = "auto" ]; then
	echo "all"
    else
	echo "${mode}"
    fi
else
    help
    exit 1
fi
