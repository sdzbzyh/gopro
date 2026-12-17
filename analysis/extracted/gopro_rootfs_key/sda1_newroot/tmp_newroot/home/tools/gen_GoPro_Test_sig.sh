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

BIN_DIR=${0%/*}\/
TMP_FILE=/tmp/Test_Mode_clear.txt
TMP_VERIFY=/tmp/Test_Mode_clear.vry
TMP_SIG=/tmp/Test_Mode_clear.sha256
KEY_FILE_NAME=GoPro-ST-Unlock-Keys.txt
OUTPUT_FILE=${KEY_FILE_NAME}
PRIVATE_KEY=${BIN_DIR}/ST_Priv_test.pem
PUBLIC_KEY=${BIN_DIR}/ST_Public_test.pem
ID_SERIAL=""
SIGNED_FILE=""
Y2014=16070
EXPIRE_DAYS=90
VERBOSE=1 #if VERBOSE=1, permanent enable it.  if VERBOSE=0, serial unlock key would enable it.
WIFI_DEBUG_LOG=/system/1210sheppard_debug.log

debug()
{
    if [ ${VERBOSE} -eq 1 ]; then
	echo "TEST_MODE: $@" >> ${WIFI_DEBUG_LOG}
    elif [ ${VERBOSE} -eq 2 ]; then
	echo "TEST_MODE: $@"
    fi
}

show_help()
{
echo "usage: -h|--help #help
-i <ID_SERIAL> #ID_SERIAL to be signed|verified
-s #sign ID_SERIAL
-v <signed_file>
-V #search signed file:GoProTranscoderTestTrigger.txt from all External USB keys
-p [Private key] #default ST_Priv_test.pem
-b [Public key] #default ST_Public_test.pem
-o [output file] #default GoProTranscoderTestTrigger.txt
-e [expire days] #default 90 days
-g <device> #get ID_SERIAL of <device>
examples:
   1, verify Signature in External USB keys
    ./gen_GoPro_Test_sig.sh -V
   2, verify ID_SERIAL and Signature file
    ./gen_GoPro_Test_sig.sh -v /media/sdc1-wnc_gopro/GoProTranscoderTestTrigger.txt -i Sony_Storage_Media_5A08090843474-0:0
    ./gen_GoPro_Test_sig.sh -v /media/sdc1-wnc_gopro/GoProTranscoderTestTrigger.txt -i Sony_Storage_Media_5A08090843474-0:0 -b ST_Public_test.pem
   3, generater a Signature file
    ./gen_GoPro_Test_sig.sh -s -i Sony_Storage_Media_5A08090843474-0:0
    ./gen_GoPro_Test_sig.sh -s -g /dev/sdc1  #get ID_SERIAL and sign
    ./gen_GoPro_Test_sig.sh -s -i Sony_Storage_Media_5A08090843474-0:0 -o ./Signature_5A08090843474.txt
    ./gen_GoPro_Test_sig.sh -s -i Sony_Storage_Media_5A08090843474-0:0 -o ./Signature_5A08090843474.txt -p ./ST_Priv_test.pem  -e 120
   4, get ID_SERIAL of <device>
    ./gen_GoPro_Test_sig.sh -g /dev/sdc1
"
}

verify_signature()
{
    [ -n "${ID_SERIAL}" ] || { echo "Empty ID_SERIAL"; return 1; }
    [ -f ${SIGNED_FILE} ] || { echo "Empty sig file ${SIGNED_FILE}"; return 1; }
    openssl des3 -d -in ${SIGNED_FILE} -out ${TMP_VERIFY} -k "morega" -base64
    dd if=${TMP_VERIFY} of=${TMP_FILE} bs=1 skip=128 2>/dev/null
    dd if=${TMP_VERIFY} of=${TMP_SIG} bs=1 count=128 2>/dev/null
    openssl dgst -sha256 -verify ${PUBLIC_KEY} -signature ${TMP_SIG} ${TMP_FILE} || { rm -rf ${TMP_SIG} ${TMP_FILE} ${TMP_VERIFY}; echo "Signature verification Error"; return 1; }
    rm -rf ${TMP_SIG} ${TMP_VERIFY}
    local str1=$(cat ${TMP_FILE} | grep "^ID_SERIAL=")
    [ "${str1}" = "ID_SERIAL=${ID_SERIAL}" ] || { echo "ID_SERIAL not verified"; return 1; }
    debug "ID_SERIAL Verified: ${ID_SERIAL}"
    CURRENT_DAY=$(date +%s)
    CURRENT_DAY=$((${CURRENT_DAY}/3600/24))
    EXPIRE_DAY=$(cat ${TMP_FILE} | grep "^EXPIRE_DAY=" | cut -d "=" -f2)
    if [ ! -n "${CURRENT_DAY}" ] || [ ${CURRENT_DAY} -gt ${EXPIRE_DAY} ] || [ ${CURRENT_DAY} -lt ${Y2014} ]; then
        debug "Expired Signature:${CURRENT_DAY}  ${EXPIRE_DAY}"
	echo "Expired Signature"
        rm -rf ${TMP_FILE}
        return 1;
    else
        rm -rf ${TMP_FILE}
        debug "#Valid Signature and ID_SERIAL:${ID_SERIAL} ${CURRENT_DAY}  ${EXPIRE_DAY}" 
        echo "#Valid Signature and ID_SERIAL:${ID_SERIAL}"
	return 0
    fi
    return 0
}

get_ID_SERIAL()
{
local device=$1
    df | grep ${device} > /dev/null || { echo "Device ${device} not mounted or found"; return 1; }
    ID_SERIAL=$(udevadm info --query=property --name=${device} | egrep "^ID_SERIAL=" | awk -F = '{print $2}')
    echo "ID_SERIAL: ${ID_SERIAL}"
}

if [ ${VERBOSE} -eq 1 ] && [ ! -f ${WIFI_DEBUG_LOG} ]; then
    VERBOSE=2
fi

O=`getopt -l help -- hsVv:p:b:i:o:e:g: "$@"` || exit 1
eval set -- "$O"

debug "${0} ${@}"
while true; do
    case "$1" in
        -h|--help)
	    show_help
            ;;
        -p)
            PRIVATE_KEY="$2"
            shift
            ;;
	-b)
	    PUBLIC_KEY="$2"
            shift
            ;;
        -s)
            MODE=SIGN
            ;;
	-v) 
	    MODE=VERIFY
	    SIGNED_FILE="$2"
            shift
	    ;;
	-V) 
	    MODE=VERIFY
            shift
	    ;;
	-i) 
	    ID_SERIAL=$2
	    shift
	    ;;
	-o)
	    OUTPUT_FILE=$2
	    shift
	    ;;
	-e)
	    EXPIRE_DAYS=$2
	    shift
	    ;;
        -g)
	    get_ID_SERIAL $2
	    shift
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

if [ "${MODE}" = "SIGN" ]; then
    [ -n "${ID_SERIAL}" ] || { echo "no ID_SERIAL input"; exit 1; }
    [ -f ${PRIVATE_KEY} ] || { echo "no Private key file: ${PRIVATE_KEY}"; exit 1; }
    echo "Generate Signature file to ID_SERIAL:${ID_SERIAL}...."
    EXPIRE_DAY=$(date +%s)
    EXPIRE_DAY=$((${EXPIRE_DAY}/3600/24+${EXPIRE_DAYS}))
    debug "expire day: ${EXPIRE_DAY}"
    echo "ID_SERIAL=${ID_SERIAL}" > ${TMP_FILE}
    echo "EXPIRE_DAY=${EXPIRE_DAY}" >> ${TMP_FILE}

    openssl dgst -sha256 -sign ${PRIVATE_KEY} -out ${TMP_SIG} ${TMP_FILE} || { rm -rf ${TMP_FILE} ${TMP_SIG}; echo "Signature sign Error"; exit 1; }
    cat ${TMP_FILE} >> ${TMP_SIG}
    openssl des3 -in ${TMP_SIG}  -out ${OUTPUT_FILE} -k "morega" -base64
    rm -rf ${TMP_FILE} ${TMP_SIG}
    echo "Signature file: ${OUTPUT_FILE}"
    exit 0
fi

if [ "${MODE}" = "VERIFY" ] && [ -n "${ID_SERIAL}" ]; then
    [ -f ${SIGNED_FILE} ] || { echo "no signed file: ${SIGNED_FILE}"; exit 1; }
    [ -f ${PUBLIC_KEY} ] || { echo "no Public key file: ${PUBLIC_KEY}"; exit 1; }
    echo "Verify ID_SERIAL:${ID_SERIAL} and Signature file: ${SIGNED_FILE}...."
    verify_signature || exit 1
    exit 0
fi

if [ "${MODE}" = "VERIFY" ] && [ ! -n "${ID_SERIAL}" ]; then
    echo "Get ID_SERIAL from external USB Keys...."
    key_list=$(find /media/[ms][md][b-z]* -maxdepth 1 -type f -name ${KEY_FILE_NAME})
    [ -n "${key_list}" ] || { echo "Can not find key file ${KEY_FILE_NAME} from External USB Keys"; exit 1; }
    debug "key_list=${key_list}"
    /home/disk_info/get_disk_info.sh
    for key_file in ${key_list}; do
	disk_num=$(echo ${key_file%%[0-9]-*} | cut -c 8-14)
	tmp_serial=$(sed -n "/<Disk name=\"${disk_num}\">/,/<\/Disk>/p" /tmp/GoPro_Disk_Info.xml | grep '<ID_SERIAL>')
        debug "key_file=${key_file},disk_num=${disk_num},tmp_serial=${tmp_serial}"
        tmp_serial=${tmp_serial##*<ID_SERIAL>}
	ID_SERIAL=${tmp_serial%%</ID_SERIAL>*}
        debug "ID_SERIAL=${ID_SERIAL}"
        SIGNED_FILE=${key_file}
	verify_signature
	if [ $? -eq 0 ]; then
	    echo "#Verified Signature file:${key_file}"
	    ID_SERIAL_SHORT=$(udevadm info --query=property --name=/dev/${disk_num} | egrep "^ID_SERIAL_SHORT=" | awk -F = '{print $2}')
	    [ -n "${ID_SERIAL_SHORT}" ] && echo "#ID_SERIAL_SHORT:${ID_SERIAL_SHORT}"
	    exit 0
	fi
    done
    echo "Verification failed"
    exit 1
fi

