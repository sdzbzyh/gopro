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

while [ ! -e /proc/oc_status ]; do 
    echo "waiting for system bootup"
    sleep 3
done

echo "oc status ready, start loop"

old_usb2_status="0"
old_usb3_status="0"
old_sata_status="0"
old_sd_status="0"

while [ -e /proc/oc_status ]; do
    status=$(cat /proc/oc_status)
    usb2_status=${status:7:1}
    usb3_status=${status:6:1}
    sata_status=${status:5:1}
    sd_status=${status:4:1}
    
    if [ ${usb2_status} = "1" ]; then
        if [ ${old_usb2_status} = "0" ]; then
            echo "usb2.0 over current happened"
            old_usb2_status="1"
        fi
    else
        if [ ${old_usb2_status} = "1" ]; then
            echo "usb2.0 turned on"
            old_usb2_status="0"
        fi
    fi

    if [ ${usb3_status} = "1" ]; then
        if [ ${old_usb3_status} = "0" ]; then
            echo "usb3.0 over current happened"
            old_usb3_status="1"
        fi
    else
        if [ ${old_usb3_status} = "1" ]; then
            echo "usb3.0 turned on"
            old_usb3_status="0"
        fi
    fi

    if [ ${sata_status} = "1" ]; then
        if [ ${old_sata_status} = "0" ]; then
            echo "SATA over current happened"
            old_sata_status="1"
        fi
    else
        if [ ${old_sata_status} = "1" ]; then
            echo "SATA turned on"
            old_sata_status="0"
        fi
    fi

    if [ ${sd_status} = "1" ]; then
        if [ ${old_sd_status} = "0" ]; then
            echo "SD over current happened"
            old_sd_status="1"
        fi
    else
        if [ ${old_sd_status} = "1" ]; then
            echo "SD turned on"
            old_sd_status="0"
        fi
    fi
    sleep 2
done


