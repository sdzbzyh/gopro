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

#state: S0->eth0 off, wifi off. S1,S2->eth0 on. S3,S4->wifi on.

WIFI_CMD=/home/wifi/wifi_connect.sh
FORCE_WIFI_ON=/root/force_wifi_on
NETWORK_CONN_CONFIG=/system/configs/network_connection.config
WIFI_STATE=0
VERBOSE=1 #if VERBOSE=1, permanent enable it.  if VERBOSE=0, serial unlock key would enable it.VERBOSE=0
PAUSE=3
WIFI_DEBUG_LOG=/system/1210sheppard_debug.log
CURRENT_IP=""
PREVIOUS_IP=""
PREVIOUS_INTERFACE=""
FORMER_IP=""
NET_STATUS=0
ETH0STATUS=0
WIFISTATUS=0
SOCKET_TIMER=0
LEASE_TIME=0
arp_check=0

debug()
{
    [ ${VERBOSE} -eq 1 ] && echo "GET_IP: $@" >> ${WIFI_DEBUG_LOG}
}

select_network_config()
{
    if [ -f ${NETWORK_CONN_CONFIG} ]; then
        SEL_NETWORK=$(head -1 ${NETWORK_CONN_CONFIG})
	[ -n "${SEL_NETWORK}" ] || SEL_NETWORK=auto
	if [ "${SEL_NETWORK}" != "auto" ] && [ "${SEL_NETWORK}" != "wifi" ] && [ "${SEL_NETWORK}" != "eth0" ]; then
	    SEL_NETWORK=auto
	fi
    else
        SEL_NETWORK=auto
    fi
}

reload_network_status()
{
    select_network_config
    if [ "${SEL_NETWORK}" = "auto" ]; then
        NET_STATUS=`cat /sys/class/net/eth0/carrier 2>/dev/null`
        if [ ! -n "${NET_STATUS}" ]; then
            NET_STATUS=0
        fi
    elif [ "${SEL_NETWORK}" = "eth0" ]; then
	NET_STATUS=1
    elif [ "${SEL_NETWORK}" = "wifi" ]; then
	NET_STATUS=0
    fi
}

reload_eth0status()
{
    ETH0STATUS=`cat /sys/class/net/eth0/carrier 2>/dev/null`
    if [ ! -n "${ETH0STATUS}" ]; then
        ETH0STATUS=0
    fi
}

reload_wifistatus()
{
    WIFISTATUS=`cat /sys/class/net/wlan0/carrier 2>/dev/null`
    if [ ! -n "${WIFISTATUS}" ]; then
        WIFISTATUS=0
    fi
}


ON_eth0()
{
    debug "******     Ethernet cable is connected now at $(date) ..."
    ifdown eth0
    sleep 2
    ifup eth0
    logger -s "******     Ethernet cable is connected now at $(date) ..."
}


OFF_eth0()
{
    debug "******     Ethernet cable is NOT connected now at $(date) ..."
    #ifdown eth0  #will shut down driver
    ifconfig eth0 0.0.0.0 up
    logger -s "******     Ethernet cable is NOT connected now at $(date) ..."
    sleep 2
}

send_socket()
{
    local interface=$1
    local ip_str=`ifconfig | grep ^${interface} -A 1  | tail -n 1 | head -c 20 | tail -c 10`
    local buffer_events_file=/tmp/devevents_buffer.tmp
    local devents_socket=/root/devevents

    if [ "${ip_str}" == "inet addr:" ]; then
        CURRENT_IP=`ifconfig | grep ^${interface} -A 2 | grep "addr:" | cut -d: -f2 | cut -d\  -f1`
    else
        CURRENT_IP="0.0.0.0"
    fi
    [ "${FORMER_IP}" = "${CURRENT_IP}" ] || { FORMER_IP=${CURRENT_IP}; SOCKET_TIMER=0; }
    SOCKET_TIMER=$((SOCKET_TIMER+1))
    if [ ${SOCKET_TIMER} -le 10 ] || [ $((${SOCKET_TIMER}%10)) -eq 9 ]; then
        reload_network_status
        reload_wifistatus
	if [ "${NET_STATUS}" = "0" ] && [ "${interface}" = "eth0" ]; then
	    CURRENT_IP="0.0.0.0"
	elif [ "${WIFISTATUS}" = "0" ] && [ "${interface}" = "wlan0" ]; then
	    CURRENT_IP="0.0.0.0"
	fi
	if [ "${PREVIOUS_IP}" != "${CURRENT_IP}" ] || [ "${PREVIOUS_INTERFACE}" != "${interface}" ]; then
	    if [[ -e /root/ipchange ]]; then 
		debug "send socket:${interface} ${CURRENT_IP}"
                socket tcp /root/ipchange "${interface} ${CURRENT_IP}"
	        PREVIOUS_IP=${CURRENT_IP}
	        PREVIOUS_INTERFACE=${interface}
	    #else
		#debug "socket not ready:${interface} ${CURRENT_IP}"
	    fi
	fi
    fi
    if [ -e ${devents_socket} ] && [ -f ${buffer_events_file} ]; then
	while read events_line; do
	    socket tcp ${devents_socket} "${events_line}"
	    sleep 1
	    debug "send buffered devents to ${devents_socket}:${events_line}" 
	done < ${buffer_events_file}
	rm -rf ${buffer_events_file}
    fi
}

    dd if=/dev/mtdblock2 skip=$((0x10000/512)) count=1 2>/dev/null | head -c 11 | grep "^ST_DEBUG=ON" && VERBOSE=1
    while [ ! -e /sys/class/net/wlan0/carrier ]; do 
	debug "waiting for wifi driver ready..."
	sleep 3
    done
    touch ${FORCE_WIFI_ON} #remove auto switching in kernel to allow control wifi in app
    reload_network_status
    
    if [ "${NET_STATUS}" = "0" ]; then
	STATE=S4
    elif [ "${NET_STATUS}" = "1" ]; then
	STATE=S2
    else 
	STATE=S0
    fi
    OLD_STATE=S_STAR
    while [ 1 ]; do
	if [ "${STATE}" != "${OLD_STATE}" ]; then
	    debug "switch from ${OLD_STATE} to ${STATE}, SEL_NETWORK=${SEL_NETWORK}, NET_STATUS=${NET_STATUS}"
	    OLD_STATE=${STATE}
	fi
        case "${STATE}" in
	    S0) reload_network_status
		if [ "${NET_STATUS}" = "1" ]; then
		    STATE=S1
		else 
		    reload_wifistatus
		    STATE=S3
		fi
	    ;;
	    S1) reload_network_status
		if [ "${NET_STATUS}" = "1" ]; then
		    ON_eth0
		    STATE=S2
    		else
		    STATE=S4
    		fi
	    ;;
	    S2) reload_network_status
		if [ "${NET_STATUS}" = "0" ]; then
		    OFF_eth0
		    STATE=S3
		else
		    send_socket eth0
		fi
		reload_eth0status
		if [ "${ETH0STATUS}" = "0" ]; then
		    OFF_eth0
		    STATE=S0
	        else
		    ETH0_IP=$(ifconfig | grep ^eth0 -A 2 | grep "inet addr:" | cut -d: -f2 | cut -d\  -f1)
		    if [ "${ETH0_IP}" = "" ]; then
			ON_eth0
		    fi
		fi
	    ;;
	    S3) reload_network_status
		if [ "${NET_STATUS}" = "0" ]; then
		    STATE=S4
		else 
		    STATE=S2
		fi
	    ;;
	    S4) reload_network_status
		if [ "${NET_STATUS}" = "1" ]; then
		    STATE=S1
		else
		    send_socket wlan0		
		fi
	    ;;
	    *)  debug "unknown STATE=${STATE}, goto S0"
		STATE=S0
	    ;;
	esac
	sleep ${PAUSE}
	LEASE_TIME=$((LEASE_TIME+1))
	if [ ${LEASE_TIME} -ge 40 ]; then #release every 2mins
	    reload_network_status
	    if [ "${NET_STATUS}" = "1" ]; then
		LEASE_TIME=0
	        cat /etc/network/interfaces | grep 'iface eth0' | grep 'dhcp' > /dev/null
                if [ $? -eq 0 ]; then
		    arp_check=$((arp_check+1))
		    ARP_status=0
		    if [ ${arp_check} -gt 3 ]; then 
			ARP_status=1
			arp_check=0
			Gate_Way_IP=`route -n | grep 'UG[ \t]' | awk '{print $2}'`
			if [ -n "${Gate_Way_IP}" ]; then
			    for i in 1 2 3 4; do
				arping ${Gate_Way_IP} -c 5 -w 200 -f -I eth0 -q && { ARP_status=0; break; }
				sleep ${PAUSE}
			    done
			fi
		    fi
		    if [ ${ARP_status} -ne 0 ]; then
			debug "#release DHCP"
                        kill -SIGUSR1 `cat /var/run/udhcpc.eth0.pid`
		    fi
                fi
	    fi 
	fi
    done


