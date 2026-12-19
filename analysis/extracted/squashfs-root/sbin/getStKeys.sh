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
BIN_GET_PARAs=/home/tools/program_PRD_PARAs.sh
PUB_KEY=""
SEED_KEY=""
SIGNATURE_KEY=""
CHIP_ID=""

show_help()
{
echo "    usage:
	getStKeys.sh #default - print out usage
	getStKeys.sh p #return publick key, 32 bytes
	getStKeys.sh r #return random seed, 32 bytes
	getStKeys.sh s #return signature, 64 bytes
	getStKeys.sh i #return chip id, 16 bytes
	getStKeys.sh a #return above four items, public_key random_seed signature chip id, seperate by space
"
}

[ "$#" -ne 1 ] && { show_help; exit 1; }

mode=$1
if [ "${mode}" != "p" -a "${mode}" != "r" -a "${mode}" != "s" -a "${mode}" != "i" -a "${mode}" != "a" ] ; then
    show_help
    exit 1
fi

if [ "${mode}" = "p" -o "${mode}" = "a" ]; then
    PUB_KEY=$(${BIN_GET_PARAs} -S | grep "^Public Key:" | awk '{print $3}')
    [ "${mode}" = "p" ] && { echo "${PUB_KEY}"; exit 0; }
fi

if [ "${mode}" = "r" -o "${mode}" = "a" ]; then
    SEED_KEY=$(${BIN_GET_PARAs} -S | grep "^SEED:" | awk '{print $2}')
    [ "${mode}" = "r" ] && { echo "${SEED_KEY}"; exit 0; }
fi

if [ "${mode}" = "s" -o "${mode}" = "a" ]; then
    SIGNATURE_KEY=$(${BIN_GET_PARAs} -S | grep "^SIGNATURE:" | awk '{print $2}')
    [ "${mode}" = "s" ] && { echo "${SIGNATURE_KEY}"; exit 0; }
fi

if [ "${mode}" = "i" -o "${mode}" = "a" ]; then
    CHIP_ID=$(get_version -i | awk '{print $3}' | sed 's/^0x//g')
    [ "${mode}" = "i" ] && { echo "${CHIP_ID}"; exit 0; }
fi

if [ "${mode}" = "a" ]; then
    echo "${PUB_KEY} ${SEED_KEY} ${SIGNATURE_KEY} ${CHIP_ID}"
fi
