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
DEV=/dev/mtdblock2
VERBOSE=1 #if VERBOSE=1, permanent enable it.  if VERBOSE=0, serial unlock key would enable it.VERBOSE=0
WIFI_DEBUG_LOG=/system/1210sheppard_debug.log

debug()
{
    [ ${VERBOSE} -eq 1 ] && echo "GET_IP: $@" >> ${WIFI_DEBUG_LOG}
}

show_help()
{
echo "usage: -h|--help #help
-z display all the Parameters in NOR Flash
-R <CLEAR|????> reg_domain: #ADDR:0x7E0010-0x7E001F #e.g. $0 -R 003A
"
}

access_NOR_parameter()
{
local mode=$1
local offset=$2
local space=$3  #reserved size
local size=$4  #actual size
local len=0
    if [ "${mode}" == "p" ] || [ "${mode}" == "P" ]; then
	local value=$5
	len=${#value}
	[ ${len} -gt ${size} ] && len=${size}
        echo -e "${value}\c" | dd of=${DEV} bs=1 seek=$((${offset})) count=${len} 2>/dev/null
	dd if=/dev/zero of=${DEV} bs=1 seek=$((${offset}+${len})) count=$((${space}-${len})) 2>/dev/null
	return 0
    fi    
    if [ "${mode}" == "r" ] || [ "${mode}" == "R" ]; then
        TMP_VALUE=$(dd if=${DEV} bs=1 skip=$((${offset})) count=${size} 2>/dev/null)
	return 0
    fi
    return 1
}

REG_DOMAIN()
{
	if [ "${1}" == "r" ] || [ "${1}" == "R" ]; then
		local HEX_CHAR="0123456789ABCDEF"
		local region_domain=
		access_NOR_parameter r 0x10010 16 16 || { echo "Access error"; return 1; }

		for i in `seq 0 $((${#TMP_VALUE}-1))`; do
			if [ -n "`echo ${HEX_CHAR} | grep "${TMP_VALUE:$i:1}"`" ]; then
				region_domain=${region_domain}${TMP_VALUE:$i:1}
			else
				break
			fi
		done

		if [ ${#region_domain} -ne 4 ]; then
			region_domain=
		fi

		echo "REG_DOMAIN: ${region_domain}"
	elif [ "${1}" == "p" ] || [ "${1}" == "P" ]; then
		local value=$(echo $2 | tr '[:lower:]' '[:upper:]')
		if [ "${value}" == "CLEAR" -o "${value}" == "RESET" ]; then
			local hex_value="\xff\xff\xff\xff\xff\xff\xff\xff\xff\xff\xff\xff\xff\xff\xff\xff"
			echo "#program REG_DOMAIN: \"\""
			access_NOR_parameter p 0x10010 16 16 "${hex_value}" || { echo "Access error"; return 1; }
		else
			local HEX_CHAR="0123456789ABCDEF"
			local legal_region=0
			if [ ${#value} -eq 4 ]; then
				for i in `seq 0 $((${#value}-1))`; do
					if [ -n "`echo ${HEX_CHAR} | grep "${value:$i:1}"`" ]; then
						legal_region=1
					else
						legal_region=0
						break
					fi
				done
			fi

			if [ ${legal_region} -eq 0 ]; then
				echo "Illegal reg_domain: ${value}, won't set"
				return 1
			else
				echo "#program REG_DOMAIN: ${value}"
				access_NOR_parameter p 0x10010 16 16 ${value} || { echo "Access error"; return 1; }
			fi
		fi
	fi
}

Display_PARAs()
{
    REG_DOMAIN r
}

O=`getopt -l help -- hR:z "$@"` || exit 1
eval set -- "$O"

debug "${0} ${@}" 

rtn_val=0
while true; do
    case "$1" in
        -h|--help)
        show_help
        ;;
        -R)
        REG_DOMAIN p $2
        rtn_val=$?
        shift
        ;;
        -z)
        Display_PARAs
        ;;
        (--) shift
        break
        ;;                             
        (-*) echo "$0: error - unrecognized option $1" 1>&2
        exit 1
        ;;         
        (*)  break
        ;;
    esac
    shift
done

exit ${rtn_val}
