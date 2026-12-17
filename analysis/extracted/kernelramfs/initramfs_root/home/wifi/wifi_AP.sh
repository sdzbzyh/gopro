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
AP_CONF=/root/softap_wpa2.conf
AP_MGMT_APP=/usr/local/bin/AP_mgmt
AP_CHANNEL=11
AP_SECURITY=WPA2
AP_SSID_DEFAULT=Supertubes
AP_PWD_DEFAULT=12345678
AP_IP_DEFAULT=192.168.3.1
DHCP_CONF=/root/MACs/dhcp.conf
AP_MODE_STATUS=/tmp/WIFI_AP_MODE_ON
VERBOSE=1
WIFI_DEBUG_LOG=/system/1210sheppard_debug.log

debug()
{
    [ ${VERBOSE} -eq 1 ] && echo "AP_MODE: $@" >> ${WIFI_DEBUG_LOG}
}

turn_off_wifi_AP()
{
    logger -s ">>> turn_off_wifi_AP():... >>>"
    ${AP_MGMT_APP} -c ${AP_CHANNEL} -i ${AP_SSID} -s ${AP_SECURITY} -p ${AP_PWD} -m OFF -f ${AP_CONF}
    [ -f /var/run/dhcpd.pid ] && { kill `cat /var/run/dhcpd.pid`;rm -f /var/db/dhcpd.leases;rm -f /var/run/dhcpd.pid; }
    rm -f ${AP_MODE_STATUS}
	ifconfig ap0 down
	sleep 1
    debug "turn off wifi AP mode"
	logger -s "<<< turn_off_wifi_AP(): done <<<"
    return 0
}

turn_on_wifi_AP()
{
    logger -s ">>> turn_on_wifi_AP():... >>>"
    touch ${AP_MODE_STATUS}
    #/home/wifi/wifi_connect.sh -m off
    ${AP_MGMT_APP} -c ${AP_CHANNEL} -i ${AP_SSID} -s ${AP_SECURITY} -p ${AP_PWD} -m ${MODE} -f ${AP_CONF}
    touch /root/MACs/dhcpd.leases || return 1
    ifconfig ap0 ${AP_IP_DEFAULT} netmask 255.255.255.0 || return 1
    cp -f /usr/default_configs/dhcp.conf ${DHCP_CONF} || return 1
    dhcpd ap0 -cf ${DHCP_CONF} -lf /root/MACs/dhcpd.leases || return 1
    debug "add multicast routing table"
    route add -net 224.0.0.0 netmask 224.0.0.0 ap0
    debug "turn on wifi AP mode"
	logger -s "<<< turn_on_wifi_AP(): done <<<"
    return 0
}

debug "${0} ${@}"
[ $# -lt 1 ] && { echo "usage: $0 <on|off>"; exit 1; }
MODE=$(echo $1 | tr [a-z] [A-Z])

if [ "${MODE}" != "ON" ] && [ "${MODE}" != "OFF" ]; then
    echo "usage: $0 <on|off>"; exit 1;
fi

if [ -f /root/MACs/AP-SSID ]; then 
    AP_SSID=$(cat /root/MACs/AP-SSID )
else
    AP_SSID=${AP_SSID_DEFAULT}
fi

if [ -f /root/MACs/AP-PWD ]; then 
    AP_PWD=$(cat /root/MACs/AP-PWD )
else
    AP_PWD=${AP_PWD_DEFAULT}
fi

debug "channel=${AP_CHANNEL},ssid=${AP_SSID},security=${AP_SECURITY},password=${AP_PWD},mode=${MODE},config=${AP_CONF}"
if [ "${MODE}" = "ON" ]; then
    [ -f ${AP_MODE_STATUS} ] && turn_off_wifi_AP
    turn_on_wifi_AP
fi

if [ "${MODE}" = "OFF" ]; then
    turn_off_wifi_AP
fi

