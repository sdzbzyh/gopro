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
source /home/wifi/wifi_connect_funcs.sh

WIFI_DEVICE=wlan0
WPA_PID=/var/run/PID_wpa_supplicant
WPA_CONFIG=/system/configs/wpa_supplicant/wpa_supplicant.conf
WIFI_CONFIG_FILE=/system/configs/wpa_supplicant/Wifi_IP.conf
WPA_SUPPLICANT_CMD="wpa_supplicant -B -i${WIFI_DEVICE} -c${WPA_CONFIG} -Dnl80211 -P ${WPA_PID}"
WPA_CLIENT_CMD="wpa_cli -i ${WIFI_DEVICE}"
WIFI_LIST_TMP=/dev/shm/wifi_${WIFI_DEVICE}_list.tmp
WIFI_DEAMON_PID=/var/run/PID_wifi_deamon
WIFI_DEBUG_LOG=/system/1210sheppard_debug.log
WIFI_STATE=0
WIFI_CONNECTED=0
VERBOSE=1 #if VERBOSE=1, permanent enable it.  if VERBOSE=0, serial unlock key would enable it.VERBOSE=0
MODE=""
LIST=""
WIFI_VISIBLE_STATUS=""
WIFI_SSID=""
WIFI_AUTOKEY=""
WIFI_WEP=""
WIFI_PSK=""
WIFI_SECURITY=""
WIFI_IP_CONFIG=""
ETH0_IP_CONFIG=""
WIFI_AUTO_CONNECT=""
SHOW_WIFI_STATUS=""
WIFI_DEAMON=""
HOSTNAME=$(hostname)
RETURN_CODE=0

show_help()
{
    [ -f /home/wifi/help_wifi.txt ] && cat /home/wifi/help_wifi.txt | awk '{print "\t"$0}'
}


dd if=/dev/mtdblock2 skip=$((0x10000/512)) count=1 2>/dev/null | head -c 11 | grep "^ST_DEBUG=ON" > /dev/null && VERBOSE=1
#set -o errexit -o noclobber -o nounset -o pipefail
params="$(getopt -o hsm:lLcu -l help,verbose,mode:,ssid:,key:,wep:,psk:,security:,config:,eth0:,auto:,deamon:,list,LIST,connect,user --name "$0" -- "$@")"
eval set -- "$params"
debug "${0} ${@}" 

while true
do
    case "$1" in
        -h|--help)
	    show_help
            shift
            ;;
        --verbose)
            VERBOSE=1
	    shift
	    ;;
        -m|--mode)
            MODE=$2
            shift 2
            ;;
	-s|--status)
            SHOW_WIFI_STATUS=show_wifi_status
            shift
            ;;
        -l|--list|-L|--LIST)
            LIST=scan_wifi
            shift
            ;;
        -c|--connect)
            WIFI_VISIBLE_STATUS=visible
	    shift
            ;;
	--ssid)
	    WIFI_SSID=$2
	    shift 2
	    ;;
	--key)
	    WIFI_AUTOKEY=$2
	    shift 2
	    ;;
        -u|--user)
            WIFI_VISIBLE_STATUS=invisible
            shift
            ;;
	--wep)
	    WIFI_WEP=$2
	    shift 2
	    ;;
	--psk)
	    WIFI_PSK=$2
	    shift 2
	    ;;
	--security)
	    WIFI_SECURITY=$2
	    shift 2
	    ;;
	--config)
	    WIFI_IP_CONFIG=$2
	    shift 2
	    ;;
	--eth0)
	    ETH0_IP_CONFIG=$2
	    shift 2
	    ;;
	--auto)
	    WIFI_AUTO_CONNECT=$2
	    shift 2
	    ;;
	--deamon)
	    WIFI_DEAMON=$2
	    shift 2
	    ;;
        --)
            shift
            break
            ;;
        *)
            echo "Not implemented: $1" >&2
            exit 1
            ;;
    esac
done

debug "ssid=""${WIFI_SSID}" "status=""${WIFI_VISIBLE_STATUS}" "security=""${WIFI_SECURITY}" "wep=""${WIFI_WEP}" "psk=""${WIFI_PSK}" "autokey=""${WIFI_AUTOKEY}"

if [ "${MODE}" = "on" ] || [ "${MODE}" = "off" ] || [ "${MODE}" = "state" ]; then
    reset_wifi_device "${MODE}";
elif [ -n "${MODE}" ]; then
    echo "Unrecognized Command or Parameter: $0 -m ${MODE}"
    exit 1
fi

[ -f ${WIFI_DEAMON_PID} ] && kill -STOP $(cat ${WIFI_DEAMON_PID} )
get_wifi_state

if [ "${LIST}" = "scan_wifi" ]; then
    list_wifi_iwlist
fi

if [ "${WIFI_VISIBLE_STATUS}" = "visible" ] && [ -n "${WIFI_SSID}" ]; then
    connect_wifi 0 ssid="${WIFI_SSID}" key="${WIFI_AUTOKEY}" 
    [ $? -eq 0 ] && { echo "Connected to "\""${WIFI_SSID}"\"; WIFI_CONNECTED=1; } || { echo "Failed"; WIFI_CONNECTED=0; RETURN_CODE=$(($RETURN_CODE+1)); }
elif [ "${WIFI_VISIBLE_STATUS}" = "invisible" ] && [ -n "${WIFI_SSID}" ]; then
    if [ -n "${WIFI_WEP}" ]; then
        connect_wifi 1 ssid="${WIFI_SSID}" key="${WIFI_WEP}" || RETURN_CODE=$(($RETURN_CODE+1))
    elif [ -n "${WIFI_PSK}" ]; then
        connect_wifi 2 ssid="${WIFI_SSID}" key="${WIFI_PSK}" || RETURN_CODE=$(($RETURN_CODE+1))
    elif [ "${WIFI_SECURITY}" = "none" ]; then
        connect_wifi 3 ssid="${WIFI_SSID}" key="${WIFI_SECURITY}" || RETURN_CODE=$(($RETURN_CODE+1))
    else
        echo "Unrecognized WIFI Connect Command"
        [ -f ${WIFI_DEAMON_PID} ] && kill -CONT $(cat ${WIFI_DEAMON_PID} ) 
        exit 1
    fi
    [ $? -eq 0 ] && { echo "Connected to "\""${WIFI_SSID}"\"; WIFI_CONNECTED=1; } || { echo "Failed"; WIFI_CONNECTED=0; RETURN_CODE=$(($RETURN_CODE+1)); }
elif [ "${WIFI_VISIBLE_STATUS}" = "visible" ] && [ ! -n "${WIFI_SSID}" ]; then
    connect_default_wifi || RETURN_CODE=$(($RETURN_CODE+1))
fi

if [ -n "${WIFI_SSID}" ] && [ -n "${WIFI_IP_CONFIG}" ]; then
     config_wifi_IP 0 ssid="${WIFI_SSID}" ip_config="${WIFI_IP_CONFIG}" || RETURN_CODE=$(($RETURN_CODE+1))
elif  [ -n "${WIFI_SSID}" ] && [ ${WIFI_CONNECTED} -eq 1 ]; then 
     config_wifi_IP 1 ssid="${WIFI_SSID}" || RETURN_CODE=$(($RETURN_CODE+1)) #get IP config from Record File if exists
fi

if [ -n "${WIFI_SSID}" ]; then
    if [ "${WIFI_AUTO_CONNECT}" = "on" ] || [ "${WIFI_AUTO_CONNECT}" = "off" ]; then
        config_wifi_IP 2 ssid="${WIFI_SSID}" ip_config="auto_connect=${WIFI_AUTO_CONNECT}" || RETURN_CODE=$(($RETURN_CODE+1)) #set auto_connect status
    fi
fi

if [ -n "${SHOW_WIFI_STATUS}" ] && [ "${SHOW_WIFI_STATUS}" = "show_wifi_status" ]; then
    [ -n "${WIFI_SSID}" ] && show_wifi_status "${WIFI_SSID}" || show_wifi_status
fi

if [ -n "${ETH0_IP_CONFIG}" ]; then
    config_eth0_IP ip_config="${ETH0_IP_CONFIG}" || RETURN_CODE=$(($RETURN_CODE+1))
fi

if [ -n "${WIFI_DEAMON}" ]; then
    if [ "${WIFI_DEAMON}" == "on" ]; then
	{ grep "^Name:" /proc/$(cat ${WIFI_DEAMON_PID})/status | grep "wifi_connect.sh"; } > /dev/null 2>&1
        if [ $? -eq 0 ]; then
	    echo -e "Deamon is alreay running,PID=\c"; cat ${WIFI_DEAMON_PID};
	else
	    start_wifi_deamon &
	    deamon_pid=$!
	    echo ${deamon_pid} > ${WIFI_DEAMON_PID}
	    debug "deamon started pid="${deamon_pid}
	fi
    elif [ "${WIFI_DEAMON}" == "off" ]; then
        if [ -f ${WIFI_DEAMON_PID} ]; then
	    kill -CONT $(cat ${WIFI_DEAMON_PID} ) 
	    deamon_pid=$(cat ${WIFI_DEAMON_PID})
	    [ ${deamon_pid} -ne 0 ] && kill ${deamon_pid}
	    rm -rf ${WIFI_DEAMON_PID}
	    echo "Deamon is stopped"
	else
	    echo "No Deamon found"
	fi
    fi
fi
[ -f ${WIFI_DEAMON_PID} ] && kill -CONT $(cat ${WIFI_DEAMON_PID} )
exit ${RETURN_CODE}
