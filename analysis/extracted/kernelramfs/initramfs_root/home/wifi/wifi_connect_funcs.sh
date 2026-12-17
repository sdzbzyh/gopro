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
debug()
{
    [ ${VERBOSE} -eq 1 ] && echo "DEBUG: $@" >> ${WIFI_DEBUG_LOG}
}

show_wifi_status()
{
    [ ${WIFI_STATE} -eq 0 ] && { echo "WIFI is OFF"; return 2; }
    local ssid=""
    [ $# -ge 1 ] && { ssid=$1; ssid=\"${ssid}\"; }
    ${WPA_CLIENT_CMD} status | grep ^wpa_state=COMPLETED > /dev/null 
    if [ $? -eq 0 ]; then  
        local current_ssid=$(${WPA_CLIENT_CMD} status | sed -n '/^ssid=/ s///p' | sed -e 's/\\"/"/g')
        current_ssid=\"${current_ssid}\"
        debug "current_ssid:" ${current_ssid}
    fi
    if [ ! -n "${ssid}" ]; then
        echo "WIFI_Status={"
        ${WPA_CLIENT_CMD} status | sed -e 's/^/    /'
        ifconfig | sed "/^${WIFI_DEVICE}/,/)/!d" | grep "Mask:" | awk '{print $4}' | sed -e 's/:/=/g' | sed -e 's/^/    /' #get subnet mask
        local gateway=$(ip route | grep ${WIFI_DEVICE} | awk '/default/ { print $3 }')
        echo "    gateway="${gateway}
        echo "}"
        [ -n "${current_ssid}" ] && sed "/${current_ssid}=/,/\}/!d" ${WIFI_CONFIG_FILE}    
    elif [ -n "${current_ssid}" ] && [ "${current_ssid}" = "${ssid}" ]; then
        echo "WIFI_Status={"
        ${WPA_CLIENT_CMD} status | sed -e 's/^/    /'
        ifconfig | sed "/^${WIFI_DEVICE}/,/)/!d" | grep "Mask:" | awk '{print $4}' | sed -e 's/:/=/g' | sed -e 's/^/    /' #get subnet mask
        local gateway=$(ip route | grep ${WIFI_DEVICE} | awk '/default/ { print $3 }')
        echo "    gateway="${gateway}
        echo "}"
        [ -n "${current_ssid}" ] && sed "/${current_ssid}=/,/\}/!d" ${WIFI_CONFIG_FILE}    
    else
        sed "/${ssid}=/,/\}/!d" ${WIFI_CONFIG_FILE}
    fi
    return 0
}

get_wifi_state()
{
    if [ -f ${WPA_PID} ]; then  
        if [ -f /sys/class/net/${WIFI_DEVICE}/flags ]; then
	    [ $(cat /sys/class/net/${WIFI_DEVICE}/flags | grep "^0x1[0-1]03") ] && { WIFI_STATE=1; return; }
        fi
    fi
    WIFI_STATE=0
}

reset_wifi_device()
{
    local ACT=$1
    local TMP_PS_FILE=/tmp/tmp_fs_file
    local tmp_var=""
    local tmp_pid=""
    [ -f ${WPA_PID} ] && local PID=$(cat ${WPA_PID}) || PID=''
    if [ "${ACT}" = "on" ]; then
          echo "WIFI ON"
  	  ifconfig ${WIFI_DEVICE} up
	  #iw ${WIFI_DEVICE} set power_save off #disable wlan0 power management
	  sleep 2
          ps | sed -e 's/\ //g' > ${TMP_PS_FILE}
	  if [ -n "${PID}" ]; then 
	      grep "^${PID}root" ${TMP_PS_FILE} > /dev/null && debug "${PID} exists" || ${WPA_SUPPLICANT_CMD}
	  else
	      tmp_var=$(echo ${WPA_SUPPLICANT_CMD} | sed -e 's/\ //g')
	      tmp_pid=$(grep ${tmp_var} ${TMP_PS_FILE})
	      [ -n "${tmp_pid}" ] && { tmp_pid=${tmp_pid%%root*}; kill ${tmp_pid}; debug "Also kill pid ${tmp_pid}"; }
	      sleep 2
	      ${WPA_SUPPLICANT_CMD}
	  fi
    fi

    if [ "${ACT}" = "off" ]; then
          echo "WIFI OFF"
	  ${WPA_CLIENT_CMD} disconnect > /dev/null
	  ifconfig ${WIFI_DEVICE} 0.0.0.0  #reset the IP
          [ -f ${WPA_PID} ] && { cat ${WPA_PID} | xargs kill; rm -f ${WPA_PID}; }
	  ps | sed -e 's/\ //g' > ${TMP_PS_FILE}
	  tmp_var=$(echo ${WPA_SUPPLICANT_CMD} | sed -e 's/\ //g')
	  tmp_pid=$(grep ${tmp_var} ${TMP_PS_FILE})
	  [ -n "${tmp_pid}" ] && { tmp_pid=${tmp_pid%%root*}; kill ${tmp_pid}; debug "Also kill pid ${tmp_pid}"; }
	  ifconfig ${WIFI_DEVICE} down
    fi
    
    if [ "${ACT}" = "state" ]; then
	  get_wifi_state
          echo -n "WIFI "
	  if [ ${WIFI_STATE} -eq 1 ]; then
	      echo "ON"
	  else
	      echo "OFF"
	  fi
    fi
    return 0
}

list_wifi_iwlist()
{
local re_try=0
    ifconfig ${WIFI_DEVICE} | grep "UP " &>/dev/null || { echo "WIFI is OFF"; return 2; }
    for re_try in `seq 4`; do
	iw ${WIFI_DEVICE} scan > /dev/shm/iw_scan_${WIFI_DEVICE}.tmp && break
	[ ${re_try} -eq 4 ] && { debug "iw scan failed!"; return 1; }
    done
    cat /dev/shm/iw_scan_${WIFI_DEVICE}.tmp | awk -f /home/wifi/parse.awk | sort -rn -k 3 > ${WIFI_LIST_TMP}
    local wifi_name=""
    ${WPA_CLIENT_CMD} list_networks | sed '1,1d' | cut -f 2 |
    while read -r wifi_name
    do
	if [ $? -eq 0 ]; then
	    wifi_name="${wifi_name//\*/\\*}"
	    sed "/\"${wifi_name}\"/s/$/ Remembered/" -i ${WIFI_LIST_TMP}
	    grep "${wifi_name}" ${WIFI_LIST_TMP} &>/dev/null && sed "s/\"\ Remembered\ Remembered/\"\ Remembered/g" -i ${WIFI_LIST_TMP}
	    #sed -e "s/\"${wifi_name}\"/\"${wifi_name}\" Remembered/g" -i ${WIFI_LIST_TMP}
	else
	    echo "Not in range, ${wifi_name} Remembered" >> ${WIFI_LIST_TMP}
	fi
    done
    echo "BSSID / Frequency / Signale level / Security / SSID / Flags"
    #cat ${WIFI_LIST_TMP} | awk '{print $3,$4,$5,$6;}'
    cat ${WIFI_LIST_TMP} 
    return 0
}

get_WIFI_connected()
{
local timeout=0
local max_timeout=14
local ssid=$1
local network_id=$2
local line=""
local tmp_str=""
    debug "get_WIFI_connected... ${ssid}"
    while [ ${timeout} -le ${max_timeout} ]; do
	sleep 4
	timeout=$((${timeout}+1))
	line=$(${WPA_CLIENT_CMD} status 2>/dev/null | grep "^id=" | awk -F '=' '{printf $2}')
	if [[ "${line}" = "${network_id}" ]]; then
	    ${WPA_CLIENT_CMD} status | grep "wpa_state=COMPLETED" > /dev/null && { break; }
	fi
    done
    if [ ${timeout} -ge ${max_timeout} ]; then
	echo "Connection Error"
        ${WPA_CLIENT_CMD} reconfigure > /dev/null
	return 3
    fi
    ssid=\"${ssid}\"
    ${WPA_CLIENT_CMD} list_networks | grep $'\t'"\[DISABLED\]" | cut -f 1 |
    while read -r line; do
	tmp_str=$(${WPA_CLIENT_CMD} get_network ${line} ssid)
	[[ "${tmp_str}" = "${ssid}" ]] && ${WPA_CLIENT_CMD} remove_network ${line} > /dev/null
    done
    ${WPA_CLIENT_CMD} save_config >/dev/null

    tmp_str=$(printf '%s\n' "${ssid}" | sed 's/[[\.*^$/]/\\&/g') #change to 'sed' special character safe
    if [[ ! -n "$(sed "/${tmp_str}=/,/\}/!d" ${WIFI_CONFIG_FILE} | sed '1d' | sed -n -e :a -e '1,1!{P;N;D;};N;ba')" ]]; then
        echo "${ssid}={" >> ${WIFI_CONFIG_FILE}  #record default config if not exist
        echo "    IP=dhcp" >> ${WIFI_CONFIG_FILE}
        echo "    auto_connect=off" >> ${WIFI_CONFIG_FILE}
        echo "}" >> ${WIFI_CONFIG_FILE}
    fi
    return 0
}

get_dhcp_ip()
{
    echo "Obtaining IP address from $1 ..."
    local ip_addr=$(udhcpc -i ${WIFI_DEVICE} -t 10 -n -q -x hostname:${HOSTNAME} 2>&1 | grep "obtained" | cut -f 3 -d " ")
    [ -n "${ip_addr}" ] && { echo "Obtained IP:${ip_addr}"; return 0; } || { return 6; }
}

config_nameserver()
{
    local num=0
    if [ -L "/etc/resolv.conf" ]; then
    	local dns_file=$(readlink "/etc/resolv.conf") 
    else
    	local dns_file="/etc/resolv.conf"
    fi
    sed '/^$/d' -i ${dns_file} #remove blank lines
    echo "nameserver "$1 >> ${dns_file};
    [ $# -eq 2 ] &&  { echo "nameserver "$2 >> ${dns_file}; }
    local dns_num=$(grep "nameserver" ${dns_file} | wc -l)
    if [ ${dns_num} -gt 3 ]; then #max 3 nameservers 
        local total_del_num=$((${dns_num}-3))
	debug "total_del_num=" ${total_del_num}
	for num in `seq ${total_del_num}`; do
	    local del_no=$(awk '{if($1=="nameserver") print NR}' ${dns_file} | head -n 1)
	    sed -e "${del_no}d" -i ${dns_file}
	    debug "delete line "${del_no}
	done
    fi
    sed '/^$/d' -i ${dns_file} #remove blank lines
    return 0
}

config_eth0_IP()
{
    local interfaces_file=/system/configs/network/interfaces
    local para_ipconfig=`echo $1 | tr '[:upper:]' '[:lower:]'`  #change all IP config to lowercase
    echo ${para_ipconfig} | grep "ip_config=" > /dev/null && { local ipconfig=${para_ipconfig##*ip_config=}; }
    [ -n "${ipconfig}" ] || { echo "No IP Config parameter"; return 4; }
    #extract ip config parameters
    echo ${ipconfig} | grep "ip=" > /dev/null && { local ip=${ipconfig##*ip=}; ip=${ip%% *}; }
    echo ${ipconfig} | grep "mask=" > /dev/null && { local mask=${ipconfig##*mask=}; mask=${mask%% *}; }
    echo ${ipconfig} | grep "gateway=" > /dev/null && { local gateway=${ipconfig##*gateway=}; gateway=${gateway%% *}; }
    echo ${ipconfig} | grep "dns1=" > /dev/null && { local dns1=${ipconfig##*dns1=}; dns1=${dns1%% *}; }
    echo ${ipconfig} | grep "dns2=" > /dev/null && { local dns2=${ipconfig##*dns2=}; dns2=${dns2%% *}; }
    debug "eth0_IP_CONFIG" "ip:"${ip} "mask:"${mask} "gateway:"$gateway "dns1:"$dns1 "dns2:"$dns2
    if [ "${ip}" = "dhcp" ]; then
	[ -f /var/run/udhcpc.eth0.pid ] && { kill $(cat /var/run/udhcpc.eth0.pid); rm -f /var/run/udhcpc.eth0.pid; }
	cp -f /usr/default_configs/network/interfaces ${interfaces_file}
    else
	grep -B 4 "auto eth0" /usr/default_configs/network/interfaces > ${interfaces_file}
	echo "iface eth0 inet static" >> ${interfaces_file}
	[ -n "${ip}" ] && echo "address ${ip}" >> ${interfaces_file}
	[ -n "${mask}" ] && echo "netmask ${mask}" >> ${interfaces_file}
	[ -n "${gateway}" ] && echo "gateway ${gateway}" >> ${interfaces_file}
	if [ -n "${dns1}" ] ||  [ -n "${dns2}" ]; then
	    config_nameserver "${dns1}" "${dns2}"
	fi
    fi
    /sbin/ifdown eth0
    /sbin/ifup eth0
    return 0
}

config_wifi_IP()
{
    local mode=$1
    local para_ssid=$2
    local tmp_str=""
    local network_id=""
    echo ${para_ssid} | grep "ssid=" > /dev/null && { local ssid=${para_ssid##*ssid=}; }
    [ -n "${ssid}" ] || { echo "E0:No ssid"; return 4; }
    ssid=\"${ssid}\"; tmp_str=$(printf '%s\n' "${ssid}" | sed 's/[[\.*^$/]/\\&/g') #change to 'sed' special character safe
    local ipconfig_rec=`sed "/${tmp_str}=/,/\}/!d" ${WIFI_CONFIG_FILE} | sed '1d' | sed -n -e :a -e '1,1!{P;N;D;};N;ba'` #read from IP config record first
    ipconfig_rec=`echo ${ipconfig_rec} | tr '[:upper:]' '[:lower:]'`  #change all IP config to lowercase
    if [ ${mode} -eq 1 ] || [ ${mode} -eq 2 ]; then  #mode=1,2: search IP from config file
       #extrace IP Config Block and remove fist line and last line
       [ -n "${ipconfig_rec}" ] || { echo "IP not configured"; return 0; }
       ipconfig=${ipconfig_rec}
       debug "IP config found in record:" ${ipconfig}
    fi

    if [ ${mode} -eq 0 ] || [ ${mode} -eq 2 ] ; then  #mode=0: with IP config
        local para_ipconfig=`echo $3 | tr '[:upper:]' '[:lower:]'`  #change all IP config to lowercase
        echo ${para_ipconfig} | grep "ip_config=" > /dev/null && { local ipconfig=${para_ipconfig##*ip_config=}; }
        [ -n "${ipconfig}" ] || { echo "No IP Config parameter"; return 4; }
    fi
    #extract ip config parameters
    echo ${ipconfig} | grep "ip=" > /dev/null && { local ip=${ipconfig##*ip=}; ip=${ip%% *}; }
    echo ${ipconfig} | grep "mask=" > /dev/null && { local mask=${ipconfig##*mask=}; mask=${mask%% *}; }
    echo ${ipconfig} | grep "gateway=" > /dev/null && { local gateway=${ipconfig##*gateway=}; gateway=${gateway%% *}; }
    echo ${ipconfig} | grep "dns1=" > /dev/null && { local dns1=${ipconfig##*dns1=}; dns1=${dns1%% *}; }
    echo ${ipconfig} | grep "dns2=" > /dev/null && { local dns2=${ipconfig##*dns2=}; dns2=${dns2%% *}; }
    echo ${ipconfig} | grep "auto_connect=" > /dev/null && { local auto_connect=${ipconfig##*auto_connect=}; auto_connect=${auto_connect%% *}; }

    if [ ${mode} -eq 0 ] || [ ${mode} -eq 2 ]; then #mode 0,2: merge record and config input
        debug "ipconfig_rec:"${ipconfig_rec}
   	if [ ! -n "${ip}" ] && [ -n "${ipconfig_rec}" ]; then
	    echo ${ipconfig_rec} | grep "ip=" > /dev/null && { local ip=${ipconfig_rec##*ip=}; ip=${ip%% *}; }
   	fi
   	if [ ! -n "${mask}" ] && [ -n "${ipconfig_rec}" ]; then
	    echo ${ipconfig_rec} | grep "mask=" > /dev/null && { local mask=${ipconfig_rec##*mask=}; mask=${mask%% *}; }
   	fi
   	if [ ! -n "${gateway}" ] && [ -n "${ipconfig_rec}" ]; then
	    echo ${ipconfig_rec} | grep "gateway=" > /dev/null && { local gateway=${ipconfig_rec##*gateway=}; gateway=${gateway%% *}; }
   	fi
   	if [ ! -n "${dns1}" ] && [ -n "${ipconfig_rec}" ]; then
	    echo ${ipconfig_rec} | grep "dns1=" > /dev/null && { local dns1=${ipconfig_rec##*dns1=}; dns1=${dns1%% *}; }
   	fi
   	if [ ! -n "${dns2}" ] && [ -n "${ipconfig_rec}" ]; then
	    echo ${ipconfig_rec} | grep "dns2=" > /dev/null && { local dns2=${ipconfig_rec##*dns2=}; dns2=${dns2%% *}; }
   	fi
   	if [ ! -n "${auto_connect}" ] && [ -n "${ipconfig_rec}" ]; then
	    echo ${ipconfig_rec} | grep "auto_connect=" > /dev/null && { local auto_connect=${ipconfig_rec##*auto_connect=}; auto_connect=${auto_connect%% *}; }
   	fi
    fi
   
    debug "WIFI_IP_CONFIG: " "SSID:"${ssid} "IPCONFIG:"${ipconfig} 
    debug "ip:"${ip} "mask:"${mask} "gateway:"$gateway "dns1:"$dns1 "dns2:"$dns2 "auto_connect:"${auto_connect}

    if [ ${mode} -eq 0 ] || [ ${mode} -eq 1 ]; then
        ${WPA_CLIENT_CMD} status | grep ^wpa_state=COMPLETED > /dev/null 
        if [ $? -eq 0 ]; then
	    network_id=$(${WPA_CLIENT_CMD} status 2>/dev/null | grep "^id=" | awk -F '=' '{printf $2}')
 	    local current_ssid=$(${WPA_CLIENT_CMD} get_network ${network_id} ssid)
            debug "current_ssid:" ${current_ssid}
            if [ "${ssid}" = "${current_ssid}" ]; then  #set up IP for current WIFI connection
	        [ -n "${ip}" ] || { echo "No IP found"; exit 1; }
	        if [ "${ip}" = "dhcp" ]; then
	            get_dhcp_ip
	        else 
		    ifconfig ${WIFI_DEVICE} ${ip} && { echo "IP: "${ip}; } ||  { echo "IP set error"; exit 1; }
                    [ -n "${mask}" ] && { ifconfig ${WIFI_DEVICE} netmask ${mask} && echo "Mask: "${mask}; } 
	            if [ -n "${gateway}" ]; then
			ip route | grep "^default" | grep ${WIFI_DEVICE} > /dev/null && route delete default ${WIFI_DEVICE}
			route add default gw ${gateway} ${WIFI_DEVICE} && echo "gatway: "${gateway}
		    fi
		    if [ -n "${dns1}" ] ||  [ -n "${dns2}" ]; then
			config_nameserver "${dns1}" "${dns2}"
		    fi
	        fi
            fi
        fi
    fi

    if [ ${mode} -eq 0 ] || [ ${mode} -eq 2 ]; then 
	tmp_str="${ssid//\*/\\*}" 
        sed "/${tmp_str}=/,/}/d" -i ${WIFI_CONFIG_FILE}  #remove old config blocks if exists
        echo "${ssid}={" >> ${WIFI_CONFIG_FILE}  #record new config block
        echo "    IP="${ip} >> ${WIFI_CONFIG_FILE}
	if [ "${ip}" != "dhcp" ]; then
            echo "    Mask="${mask} >> ${WIFI_CONFIG_FILE}
            echo "    Gateway="${gateway} >> ${WIFI_CONFIG_FILE}
            echo "    DNS1="${dns1} >> ${WIFI_CONFIG_FILE}
            echo "    DNS2="${dns2} >> ${WIFI_CONFIG_FILE}
	fi
        echo "    auto_connect="${auto_connect} >> ${WIFI_CONFIG_FILE}
        echo "}" >> ${WIFI_CONFIG_FILE}
    fi
    return 0
}

connect_wifi()
{
    [ ${WIFI_STATE} -eq 0 ] && { echo "WIFI is OFF"; return 2; }
    local para_mode=$1
    local para_ssid=$2
    local para_key=$3
    local network_no=0
    local ssid=""

    debug ${para_mode} ${para_ssid} ${para_key}
    echo ${para_ssid} | grep "ssid=" > /dev/null && { local ssid=${para_ssid##*ssid=}; }
    [ -n "${ssid}" ] || { echo "E1:No ssid"; return 4; }
 
    if [ "${para_mode}" = "0" ]; then #mode=0: connect Visible AP
        echo ${para_key} | grep "key=" > /dev/null && { local key=${para_key##*key=}; }
        debug "ssid="${ssid} "key="${key}
        list_wifi_iwlist > /dev/null

        if [ ! -n "${key}" ]; then
	    debug "connect_wifi->ssid:"${ssid}
            ${WPA_CLIENT_CMD} list_networks | grep $'\t'"${ssid}"$'\t' > /dev/null
            if [ $? -eq 0 ]; then
	        network_no=$(${WPA_CLIENT_CMD} list_networks | grep $'\t'"${ssid}"$'\t' | cut -f 1)
	        debug "Remembered: network_no=${network_no}"
	        ${WPA_CLIENT_CMD} select_network ${network_no} >/dev/null;sleep 4
	        get_WIFI_connected "${ssid}" ${network_no}
	        return $?
	    else
	        grep "\"${ssid}\"" ${WIFI_LIST_TMP} | grep "\[NONE\]" > /dev/null && { local encryption=off; }
		debug "connect_wifi->no ssid found:"
            fi
        else
            grep "\"${ssid}\"" ${WIFI_LIST_TMP} | grep "\[NONE\]" > /dev/null
	    if [ $? -eq 0 ]; then
	        local encryption=off
            else
	        grep "\"${ssid}\"" ${WIFI_LIST_TMP} | grep "\[WEP\]" > /dev/null && { local wep=${key}; } || { local psk=${key}; }
	    fi
        fi

    elif [ "${para_mode}" = "1" ] ; then #mode=1: connect Spefic AP with WEP encryption
        echo ${para_key} | grep "key=" > /dev/null && { local wep=${para_key##*key=}; }
    elif [ "${para_mode}" = "2" ] ; then #mode=2: connect Spefic AP with WPA/WPA2 encryption
        echo ${para_key} | grep "key=" > /dev/null && { local psk=${para_key##*key=}; }
    elif [ "${para_mode}" = "3" ] ; then #mode=3: connect Spefic OPEN AP
        encryption=off 
    else
        echo "Unrecognized WIFI Visibility Status"
        return 1
    fi

    debug "ssid="${ssid} "mode="${para_mode} "wep="${wep} "psk="${psk} "encryption="${encryption}

    if [ "${encryption}" = "off" ]; then
	${WPA_CLIENT_CMD} ap_scan 1 >/dev/null;sleep 2
	network_no=$(${WPA_CLIENT_CMD} add_network | tail -n 1)
	${WPA_CLIENT_CMD} set_network ${network_no} ssid \"${ssid}\" >/dev/null;sleep 1;
	${WPA_CLIENT_CMD} set_network ${network_no} key_mgmt NONE >/dev/null;sleep 1;
	[ "${para_mode}" = "0" ] ||  { ${WPA_CLIENT_CMD} set_network ${network_no} scan_ssid 1 >/dev/null;sleep 1; }
	${WPA_CLIENT_CMD} select_network ${network_no} >/dev/null;sleep 4
	get_WIFI_connected "${ssid}" ${network_no}
	return $?
    fi
    if [ -n "${psk}" ]; then
	${WPA_CLIENT_CMD} ap_scan 1 >/dev/null;sleep 2
	network_no=$(${WPA_CLIENT_CMD} add_network | tail -n 1)
	${WPA_CLIENT_CMD} set_network ${network_no} ssid \"${ssid}\" >/dev/null;sleep 2;
	${WPA_CLIENT_CMD} set_network ${network_no} psk \"${psk}\" >/dev/null;sleep 2;
	[ "${para_mode}" = "0" ] ||  { ${WPA_CLIENT_CMD} set_network ${network_no} scan_ssid 1 >/dev/null;sleep 1; }
	${WPA_CLIENT_CMD} select_network ${network_no} >/dev/null;sleep 4
	get_WIFI_connected "${ssid}" ${network_no}
	return $?
    fi
    if [ -n "${wep}" ]; then
	${WPA_CLIENT_CMD} ap_scan 1 >/dev/null;sleep 2
	network_no=$(${WPA_CLIENT_CMD} add_network | tail -n 1)
	${WPA_CLIENT_CMD} set_network ${network_no} ssid \"${ssid}\" >/dev/null;sleep 1;
	${WPA_CLIENT_CMD} set_network ${network_no} key_mgmt NONE >/dev/null;sleep 1;
	if [ ${#wep} -eq 5 ] || [ ${#wep} -eq 13 ]; then
            ${WPA_CLIENT_CMD} set_network ${network_no} wep_key0 \"${wep}\" >/dev/null;sleep 1;
        elif [ ${#wep} -eq 10 ] || [ ${#wep} -eq 26 ]; then
	    ${WPA_CLIENT_CMD} set_network ${network_no} wep_key0 ${wep} >/dev/null;sleep 1;
	else
	    ${WPA_CLIENT_CMD} remove ${network_no} > /dev/null
	    echo "Unrecognized WEP Key type"
	    return 6
	fi
	${WPA_CLIENT_CMD} set_network ${network_no} wep_tx_keyidx 0 >/dev/null;sleep 1;
	[ "${para_mode}" = "0" ] ||  { ${WPA_CLIENT_CMD} set_network ${network_no} scan_ssid 1 >/dev/null;sleep 1; }
	${WPA_CLIENT_CMD} select_network ${network_no} >/dev/null;sleep 4
	get_WIFI_connected "${ssid}" ${network_no}
	return $?
    fi
    echo "No Key found"
    return 5
}

start_wifi_deamon()
{
    local wifi_state=""
    local wifi_ipaddress=""
    local wifi_name=""
    local timeout=0
    local rec_ssid=""
    local TIMEOUT_VALUE=15
    local connected=0
    while [ 1 ]; do
	sleep 5	
	rec_ssid=""  #clear
	wifi_name=""
	timeout=0
	connected=0
	while [ ${timeout} -le ${TIMEOUT_VALUE} ]; do
	    timeout=$((${timeout}+1))
	    wifi_state=$(${WPA_CLIENT_CMD} status | grep ^wpa_state= | cut -f2 -d "=")
	    ip_address=$(${WPA_CLIENT_CMD} status | grep ^ip_address= | cut -f2 -d "=")
	    if [ ! -n "${ip_address}" ] || [ ! -n "${wifi_state}" ] || [ "${wifi_state}" != "COMPLETED" ]; then
	        sleep 2
	    else
		break
	    fi
        done
        if [ ${timeout} -gt ${TIMEOUT_VALUE} ]; then
	    debug "deamon->Loss connection"
	    if [ -f ${WIFI_CONFIG_FILE} ]; then 
		cat ${WIFI_CONFIG_FILE} | sed '1!G;h;$!d' | grep '^"' | cut -f1 -d "=" |  #read SSID from IP Config file in reverse order
	        while read -r rec_ssid; do
		    ${WPA_CLIENT_CMD} status | grep "^wpa_state=COMPLETED" 1>/dev/null 2>&1
		    if [ $? -eq 0 ]; then
		       ${WPA_CLIENT_CMD} status | grep "^ip_address=" 1>/dev/null 2>&1 && { debug "completed,skip->"${rec_ssid}; continue; }
   		    fi
		    debug "rec_ssid:" ${rec_ssid}
		    sed "/${rec_ssid}=/,/\}/!d" ${WIFI_CONFIG_FILE} | grep "auto_connect=on" > /dev/null
		    if [ $? -eq 0 ]; then
		        debug "deamon->auto_connect=on" ${rec_ssid}
	                ${WPA_CLIENT_CMD} list_network | sed -e "1,1d" | cut -f 2 | sed '/^$/d' |  #read SSID from remembered list
                        while read -r wifi_name; do
			    [ ${connected} -eq 1 ] && { debug "connected="${connected} "skip->"${wifi_name}; continue; }
		            wifi_name=${wifi_name}
			    echo "${rec_ssid}" | grep "${wifi_name}" > /dev/null
			    if [ $? -eq 0 ]; then
			        #iwlist ${WIFI_DEVICE} scanning | grep "ESSID:" | grep "${rec_ssid}" > /dev/null #check if SSID available
				iw ${WIFI_DEVICE} scan | grep "SSID:" | grep "${wifi_name}" > /dev/null #check if SSID available
			        if [ $? -eq 0 ]; then
	                            debug "deamon-> found/connect to wifi_name:"${wifi_name}
			            connect_wifi 0 ssid="${wifi_name}" key=""
			            [ $? -eq 0 ] && { echo "Connected to: "\""${wifi_name}"\"; config_wifi_IP 1 ssid="${wifi_name}"; connected=1; }
				fi
			    fi
		        done
		    fi
		done
	    fi  
	else
	    debug "deamon->connection is OK"        
	fi
    done	    
}

connect_default_wifi()
{
    [ ${WIFI_STATE} -eq 0 ] && { echo "WIFI is OFF"; return 2; }
    local rept=0
    local current_ssid=''
    for rept in `seq 5`; do
        ${WPA_CLIENT_CMD} status | grep ^wpa_state=COMPLETED > /dev/null 
        if [ $? -eq 0 ]; then  
            local current_ssid=$(${WPA_CLIENT_CMD} status | sed -n '/^ssid=/ s///p' | sed -e 's/\\"/"/g')
            current_ssid=${current_ssid}
            debug "default_ssid:" ${current_ssid}
	    break
        fi
	sleep 4
    done
    if [ -n "${current_ssid}" ]; then
        connect_wifi 0 ssid="${current_ssid}" key=""
	config_wifi_IP 1 ssid="${current_ssid}"
    else
	echo "WIFI is not ready"; return 2;
    fi
    return 0
}
