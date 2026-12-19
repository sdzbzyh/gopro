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
source /home/disk_info/smart_info_func.sh

VERBOSE=0
MEDIA_INFO_OUTPUT=/tmp/GoPro_Smart_Info.xml

debug()
{
    [ ${VERBOSE} -eq 1 ] && echo "DEBUG: $@"
}

end_separator()
{
    local DISK=$1
    echo -e "\t</Disk>" >> ${MEDIA_INFO_OUTPUT}
}

DISK_LIST=$(smartctl --scan | awk '{print $1}')
debug "Disk List:" ${DISK_LIST}
echo "<Disk_Smart_Info>" > ${MEDIA_INFO_OUTPUT}
for DISK in ${DISK_LIST}; do
    check_smart ${DISK} || { echo "${DISK} doesn't support SMART"; continue; }
    echo -e  "\t<Disk name=\"`basename ${DISK}`\">" >> ${MEDIA_INFO_OUTPUT}
    echo -e "\t\t<Info>" >>${MEDIA_INFO_OUTPUT}

    smartctl -i ${DISK} | grep "^=== START OF INFORMATION SECTION ===" -A 20 | sed -e '1d' -e '/^$/d' >>${MEDIA_INFO_OUTPUT}
    echo -e "\t\t</Info>" >>${MEDIA_INFO_OUTPUT}

    temp=$(smartctl ${DISK} -l selftest | grep "^=== START OF READ SMART DATA SECTION ===" -A 3 | grep "^#" | cut -c 26-49)
    echo -e "\t\t<Self-tests>\"${temp}\"</Self-tests>" >> ${MEDIA_INFO_OUTPUT}

    temp=$(smartctl ${DISK} -A | grep "^  9 " | cut -c 88- | awk '{print $1}')
    echo -e "\t\t<Powered_On>\"${temp}\"</Powered_On>" >> ${MEDIA_INFO_OUTPUT}

    temp=$(smartctl ${DISK} -A | grep "^ 12 " | cut -c 88- | awk '{print $1}')
    echo -e "\t\t<Power_Cycles>\"${temp}\"</Power_Cycles>" >> ${MEDIA_INFO_OUTPUT}

    temp=$(smartctl ${DISK} -A | grep "^194 " | cut -c 88- | awk '{print $1}')
    echo -e "\t\t<Temperature_Celsius>\"${temp}\"</Temperature_Celsius>" >> ${MEDIA_INFO_OUTPUT}

    temp=$(smartctl ${DISK} -A | grep "^  5 " | cut -c 88- | awk '{print $1}')
    echo -e "\t\t<Bad_Sectors>\"${temp}\"</Bad_Sectors>" >> ${MEDIA_INFO_OUTPUT}

    temp=$(smartctl ${DISK} -H | grep "^=== START OF READ SMART DATA SECTION ===" -A 1 | tail -n 1 | awk -F : '{print $2}' | tr -d " ")
    echo -e "\t\t<Self_Assement>\"${temp}\"</Self_Assement>" >> ${MEDIA_INFO_OUTPUT}

    end_separator ${DISK}
done
echo "</Disk_Smart_Info>" >> ${MEDIA_INFO_OUTPUT}

