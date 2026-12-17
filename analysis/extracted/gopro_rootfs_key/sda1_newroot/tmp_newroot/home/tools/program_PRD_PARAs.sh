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
-E <on|off> enable|disable ST_DEBUG=ON|OFF
-O <yes|no> set unit overheat flag: ST_OVERHEAT=YES|NO #e.g. $0 -O yes
-1 <Eth0 MAC> #ADDR:0x7D0000-0x7D0007 #e.g. $0 -1 D4:D9:19:01:88:00
-2 <WIFI MAC> #ADDR:0x7D0008-0x7D000F #e.g. $0 -2 CE:DA:FE:AC:E5:1C
-3 <Bluetooth MAC>  #ADDR:0x7D0010-0x7D001F #e.g. $0 -3 69:39:3d:74:3c:59
-4 <Friendly Name> #ADDR:0x7D0020-0x7D003F #e.g. $0 -4 supertube
-5 <UUID>  #ADDR:0x7D0040-0x7D005F #e.g $0 -5 \"6b1a37630b274775b1e47fa8e0150d03\"
-6 <Model No.> #ADDR:0x7D0060-0x7D007F #e.g. $0 -6 MPR05-01
-7 <Serial no.> #ADDR:0x7D0080-0x7D009F #e.g. $0 -7 PCBA132-D4D919600189
-8 <Production date> #ADDR:0x7D00A0-0x7D00BF #e.g. $0 -8 20140913
-9 <Production id> #ADDR:0x7D00C0-0x7D00DF #e.g. $0 -9 wnc12345678
-a <WIFI SSID>  #ADDR:0x7D00E0-0x7D00FF #e.g. $0 -a ST_0789
-b <WIFI Password>   #ADDR:0x7D0100-0x7D011F #e.g. $0 -b ST_078989
-c <URL to auto recovery image>
    #e.g. $0 -c \"http://192.168.10.100/firmwares/st_images http://supertubes-fw.gopro-platform.com/firmwares/st_images\"
-d <Public key> #ADDR: 0x7D0300-0x7D031F #e.g. $0 -d \"00112233445566778899aabbccddeeff00112233445566778899aabbccddeeff\"
-e <Seed> #ADDR: 0x7D0320 - 0x7D033F #e.g. $0 -e \"0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef\"
-f <signature> #ADDR: 0x7D0340 - 0x7D037F #e.g. $0 -f \"0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef00112233445566778899aabbccddeeff00112233445566778899aabbccddeeff\"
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

access_MACs()
{
local mode=$1
local offset=$2
local space=$3  #reserved size
local size=$4  #actual size
local len=6
local num
    if [ "${mode}" == "p" ] || [ "${mode}" == "P" ]; then
	local value=$5
	len=${#value}
	[ ${len} -gt 17 ] && { echo "wrong MAC Format"; return 1; }
        for num in `seq 6`; do
	    value=$(echo ${5} | cut -f ${num} -d ":")
	    printf "%d" 0x${value} > /dev/null || { echo "wrong MAC Value: ${value}"; return 1; }
	done
	macs=\\x$(echo ${5} | tr '[:lower:]' '[:upper:]' | sed 's/:/\\x/g')\\c
        echo -e "${macs}" | dd of=${DEV} bs=1 seek=$((${offset})) count=${len} 2>/dev/null
        dd if=/dev/zero of=${DEV} bs=1 seek=$((${offset}+${len})) count=$((${space}-${len})) 2>/dev/null
	return 0
    fi
    if [ "${mode}" == "r" ] || [ "${mode}" == "R" ]; then
	TMP_MACS=$(dd if=${DEV} bs=1 skip=$((${offset})) count=${len} 2>/dev/null | hexdump -Cv | grep ^00000000 | cut -d " " -f3-8 | sed 's/\ /:/g' | tr '[:lower:]' '[:upper:]')
	return 0
    fi
    return 1
}

UUID()
{
local mode=$1
local offset=0x40
local space=32  #reserved size
local len=16 #actual size
local value=$2
local num=0

    if [ "${1}" == "p" ] || [ "${1}" == "P" ]; then
        echo "#program UUID: $2"
	num=${#value}
	[ ${num} -ne 32 ] && { echo "Wrong UUID length"; return 1; }
	for num in `echo "${value}" | sed 's/.\{4\}/& /g'`; do
	    printf "%d" 0x${num} > /dev/null || { echo "wrong UUID Value: ${value}"; return 1; }
	done
	value=\\x$(echo "${value}0" | sed 's/.\{2\}/&\\x/g')0\\c
	echo -e "${value}" | dd of=${DEV} bs=1 seek=$((${offset})) count=${len} 2>/dev/null
	dd if=/dev/zero of=${DEV} bs=1 seek=$((${offset}+${len})) count=$((${space}-${len})) 2>/dev/null
    fi
    if [ "${1}" == "r" ] || [ "${1}" == "R" ]; then
        local uuid=$(dd if=${DEV} bs=1 skip=$((${offset})) count=${len} 2>/dev/null | hexdump -Cv | awk '{for(i=2;i<=17;i++)printf "%s",$i}' | tr '[:lower:]' '[:upper:]')
        echo "UUID: ${uuid}"
    fi
}

Eth0_MAC()
{
local mode=$1
    if [ "${mode}" == "p" ] || [ "${mode}" == "P" ]; then
        echo "#program Eth0 MAC Address $2"
	access_MACs p 0 8 6 $2 || { echo "Eth0 MAC Wirte error"; return 1; }
    fi
    if [ "${mode}" == "r" ] || [ "${mode}" == "R" ]; then
        access_MACs r 0 8 6 || { echo "Eth0 MAC Read error"; return 1; }
	echo "Eth0 MAC: ${TMP_MACS}"
    fi
}

WIFI_MAC()
{
local mode=$1
    if [ "${mode}" == "p" ] || [ "${mode}" == "P" ]; then
	access_MACs p 8 8 6 $2 || { echo "WIFI MAC Wirte error"; return 1; }
    fi
    if [ "${mode}" == "r" ] || [ "${mode}" == "R" ]; then
        access_MACs r 8 8 6 || { echo "WIFI MAC Read error"; return 1; }
	echo "WIFI MAC: ${TMP_MACS}"
    fi
}

BT_MAC()
{
local mode=$1
    if [ "${mode}" == "p" ] || [ "${mode}" == "P" ]; then
        echo "#program Bluetooth MAC Address: ${2}"
	access_MACs p 16 16 6 $2 || { echo "BT MAC Wirte error"; return 1; }
    fi
    if [ "${mode}" == "r" ] || [ "${mode}" == "R" ]; then
        access_MACs r 16 16 6 || { echo "WIFI MAC Read error"; return 1; }
	echo "Bluetooth MAC: ${TMP_MACS}"
    fi
}

AP_WIFI_SSID()
{
    if [ "${1}" == "p" ] || [ "${1}" == "P" ]; then
        echo "#program WIFI AP SSID: ${2}"
	access_NOR_parameter p 0xe0 32 9 $2 || { echo "Access error"; return 1; }
    fi
    if [ "${1}" == "r" ] || [ "${1}" == "R" ]; then
      	access_NOR_parameter r 0xe0 32 9 || { echo "Access error"; return 1; }
        echo "WIFI AP SSID: ${TMP_VALUE}"
    fi
}

AP_WIFI_PWD()
{
    if [ "${1}" == "p" ] || [ "${1}" == "P" ]; then
        echo "#program WIFI AP Password $2"
        access_NOR_parameter p 0x100 32 9 $2 || { echo "Access error"; return 1; }
    fi
    if [ "${1}" == "r" ] || [ "${1}" == "R" ]; then
        access_NOR_parameter r 0x100 32 9 || { echo "Access error"; return 1; }
        echo "WIFI AP Password: ${TMP_VALUE}"
    fi
}

SERIAL_NO()
{
    if [ "${1}" == "p" ] || [ "${1}" == "P" ]; then
        echo "#program Serial no. $2"
        access_NOR_parameter p 0x80 32 32 $2 || { echo "Access error"; return 1; }
    fi
    if [ "${1}" == "r" ] || [ "${1}" == "R" ]; then
        access_NOR_parameter r 0x80 32 32 || { echo "Access error"; return 1; }
        echo "Serial no.: ${TMP_VALUE}"
    fi
}

FRIEND_ID()
{
    if [ "${1}" == "p" ] || [ "${1}" == "P" ]; then
        echo "#program Friendly Name: $2"
        access_NOR_parameter p 0x20 32 32 $2 || { echo "Access error"; return 1; }
    fi
    if [ "${1}" == "r" ] || [ "${1}" == "R" ]; then
        access_NOR_parameter r 0x20 32 32 || { echo "Access error"; return 1; }
        echo "Friendly Name: ${TMP_VALUE}"
    fi
}

PRODUCT_DATE()
{
    if [ "${1}" == "p" ] || [ "${1}" == "P" ]; then
        echo "#program Product Date: $2"
        access_NOR_parameter p 0xa0 32 8 $2 || { echo "Access error"; return 1; }
    fi
    if [ "${1}" == "r" ] || [ "${1}" == "R" ]; then
        access_NOR_parameter r 0xa0 32 8 || { echo "Access error"; return 1; }
        echo "Product Date: ${TMP_VALUE}"
    fi
}

PRODUCT_ID()
{
    if [ "${1}" == "p" ] || [ "${1}" == "P" ]; then
        echo "#program Product ID: $2"
        access_NOR_parameter p 0xc0 32 32 $2 || { echo "Access error"; return 1; }
    fi
    if [ "${1}" == "r" ] || [ "${1}" == "R" ]; then
        access_NOR_parameter r 0xc0 32 32 || { echo "Access error"; return 1; }
        echo "Product ID: ${TMP_VALUE}"
    fi
}

MODEL_NO()
{
    if [ "${1}" == "p" ] || [ "${1}" == "P" ]; then
        echo "#program Model No. $2"
        access_NOR_parameter p 0x60 32 32 $2 || { echo "Access error"; return 1; }
    fi
    if [ "${1}" == "r" ] || [ "${1}" == "R" ]; then
        access_NOR_parameter r 0x60 32 32 || { echo "Access error"; return 1; }
        echo "Model No.: ${TMP_VALUE}"
    fi
}

RECOVERY_URL()
{
    if [ "${1}" == "p" ] || [ "${1}" == "P" ]; then
        echo "#program Recovery URL: $2"
        access_NOR_parameter p 0x120 480 320 "$2" || { echo "Access error"; return 1; }
    fi
    if [ "${1}" == "r" ] || [ "${1}" == "R" ]; then
        access_NOR_parameter r 0x120 480 320 || { echo "Access error"; return 1; }
        echo -n "Recovery URL1: "; echo "${TMP_VALUE}" | awk '{print $1}'
	echo -n "Recovery URL2: "; echo "${TMP_VALUE}" | awk '{print $2}'
    fi
}

EN_DIS_ST_DEBUG()
{
    if [ "${1}" == "p" ] || [ "${1}" == "P" ]; then
	local value=$(echo $2 | tr '[:lower:]' '[:upper:]')
	value="ST_DEBUG=${value}"
	echo "#program ST_DEBUG: ${value}"
	access_NOR_parameter p 0x10000 16 16 ${value} || { echo "Access error"; return 1; }
    fi
    if [ "${1}" == "r" ] || [ "${1}" == "R" ]; then
	access_NOR_parameter r 0x10000 16 16 || { echo "Access error"; return 1; }
	echo "ST_DEBUG: ${TMP_VALUE}"
    fi
}

OVER_HEAT()
{
    if [ "${1}" == "p" ] || [ "${1}" == "P" ]; then
	local value=$(echo $2 | tr '[:lower:]' '[:upper:]')
	if [ "${value}" = "YES" ] || [ "${value}" = "NO" ]; then
	    value="ST_OVERHEAT=${value}"
	    echo "#program ST_OVERHEAT: ${value}"
	    access_NOR_parameter p 0x10020 16 16 ${value} || { echo "Access error"; return 1; }
	else
	    echo "Parameter \"${2}\" not a valid command"
	    return 1
   	fi
    fi
    if [ "${1}" == "r" ] || [ "${1}" == "R" ]; then
	access_NOR_parameter r 0x10020 16 16 || { echo "Access error"; return 1; }
	echo "ST_OVERHEAT: ${TMP_VALUE}"
    fi
}

access_NOR_parameter_in_HEX()
{
local mode=$1
local offset=$2
local space=$3  #reserved size
local len=$4  #actual size
local value=$5
local num=0
local size=$((len*2)) #string size

    if [ "${1}" == "p" ] || [ "${1}" == "P" ]; then
	num=${#value}
	[ ${num} -ne ${size} ] && { echo "Wrong length,${num}!=${size}"; return 1; }
	for num in `echo "${value}" | sed 's/.\{4\}/& /g'`; do
	    printf "%d" 0x${num} > /dev/null || { echo "Not HEX: ${value}"; return 1; }
	done
	value=\\x$(echo "${value}0" | sed 's/.\{2\}/&\\x/g')0\\c
	echo -e "${value}" | dd of=${DEV} bs=1 seek=$((${offset})) count=${len} 2>/dev/null
    fi
    if [ "${1}" == "r" ] || [ "${1}" == "R" ]; then
        TMP_VALUE=$(dd if=${DEV} bs=1 skip=$((${offset})) count=${len} 2>/dev/null | hexdump -Cv | awk '{for(i=2;i<=17;i++)printf "%s",$i}')
    fi
}

PUBLIC_KEY()
{
    if [ "${1}" == "p" ] || [ "${1}" == "P" ]; then
        echo "#program Public Key:$2"
        access_NOR_parameter_in_HEX p 0x300 32 32 $2 || { echo "Access error"; return 1; }
    fi
    if [ "${1}" == "r" ] || [ "${1}" == "R" ]; then
        access_NOR_parameter_in_HEX r 0x300 32 32 || { echo "Access error"; return 1; }
        echo "Public Key: ${TMP_VALUE}"
    fi
}

SEED_KEY()
{
    if [ "${1}" == "p" ] || [ "${1}" == "P" ]; then
        echo "#program SEED:$2"
        access_NOR_parameter_in_HEX p 0x320 32 32 $2 || { echo "Access error"; return 1; }
    fi
    if [ "${1}" == "r" ] || [ "${1}" == "R" ]; then
        access_NOR_parameter_in_HEX r 0x320 32 32 || { echo "Access error"; return 1; }
        echo "SEED: ${TMP_VALUE}"
    fi
}

SIGNATURE_KEY()
{
    if [ "${1}" == "p" ] || [ "${1}" == "P" ]; then
        echo "#program SIGNATURE:$2"
        access_NOR_parameter_in_HEX p 0x340 64 64 $2 || { echo "Access error"; return 1; }
    fi
    if [ "${1}" == "r" ] || [ "${1}" == "R" ]; then
        access_NOR_parameter_in_HEX r 0x340 64 64 || { echo "Access error"; return 1; }
        echo "SIGNATURE: ${TMP_VALUE}"
    fi
}

Display_PARAs()
{
    Eth0_MAC r
    WIFI_MAC r
    BT_MAC r
    FRIEND_ID r
    UUID r
    MODEL_NO r
    SERIAL_NO r
    PRODUCT_DATE r
    PRODUCT_ID r
    AP_WIFI_SSID r
    AP_WIFI_PWD r
    RECOVERY_URL r
    EN_DIS_ST_DEBUG r
    OVER_HEAT r
    REG_DOMAIN r
    PUBLIC_KEY r
    SEED_KEY r
    SIGNATURE_KEY r
}

O=`getopt -l help -- h1:2:3:4:5:6:7:8:9:a:b:c:d:e:f:E:O:R:Sz "$@"` || exit 1
eval set -- "$O"

debug "${0} ${@}" 

while true; do
    case "$1" in
        -h|--help)
	    show_help
            ;;
        -1)
            Eth0_MAC p "$2"
            shift
            ;;
	-2)
	    WIFI_MAC p "$2"
            shift
            ;;
        -3)
            BT_MAC p "$2"
            shift
            ;;
	-4) 
	    FRIEND_ID p "$2"
	    shift
	    ;;
	-5) 
	    UUID p "$2"
	    shift
	    ;;
	-6) 
	    MODEL_NO p "$2"
	    shift
	    ;;
	-7) 
	    SERIAL_NO p "$2"
	    shift
	    ;;
	-8) 
	    PRODUCT_DATE p "$2"
	    shift
	    ;;
	-9) 
	    PRODUCT_ID p "$2"
	    shift
	    ;;
        -a)
            AP_WIFI_SSID p "$2"
	    shift
            ;;
        -b)
            AP_WIFI_PWD p "$2"
	    shift
            ;;
        -c)
            RECOVERY_URL p "$2"
	    shift
            ;;
	-d)
	    PUBLIC_KEY p "$2"
	    shift
	    ;;
	-e)
	    SEED_KEY p "$2"
	    shift
	    ;;
	-f)
	    SIGNATURE_KEY p "$2"
	    shift
	    ;;
	-E)
	    EN_DIS_ST_DEBUG p "$2"
	    shift
	    ;;
	-O)
	    OVER_HEAT p "$2"
	    shift
	    ;;
    	-R)
            REG_DOMAIN p "$2"
            rtn_val=$?
            shift
            ;;
	-z)
	    Display_PARAs
	    ;;
	-S)
	    PUBLIC_KEY r
    	    SEED_KEY r
    	    SIGNATURE_KEY r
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


