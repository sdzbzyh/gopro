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
SYSTEM_DEBUG_LOG=/system/1210sheppard_debug.log
TEST_TAR_FILE=/mnt/moregafw/testapp.tar

debug()
{
    echo "morega_init: $@" >> ${SYSTEM_DEBUG_LOG}
}

check_test_mode()
{
    /home/tools/gen_GoPro_Test_sig.sh -V > /tmp/GoPro_Test_sig.log
    if [ $? -eq 0 ]; then
	echo "#Unlock System: enable SSH and Telnet (TBD)..."
	ID_SERIAL=$(cat /tmp/GoPro_Test_sig.log | grep "^#Valid Signature and ID_SERIAL:" | cut -c 32-)
	SIG_FILE=$(cat /tmp/GoPro_Test_sig.log | grep "^#Verified Signature file:" | cut -c 26-)
	ID_SERIAL_SHORT=$(cat /tmp/GoPro_Test_sig.log | grep "^#ID_SERIAL_SHORT:" | cut -c 18-)
	[ -n "${ID_SERIAL_SHORT}" ] || ID_SERIAL_SHORT=${ID_SERIAL}
	debug "#Unlock System: enable SSH and Telnet.IDs:${ID_SERIAL} ${SIG_FILE} ${ID_SERIAL_SHORT}"
    else
	debug "#Lock System: disable SSH and Telnetd (TBD)..."
    fi
    [ -d /morega/testapp ] && { rm -rf /morega/testapp && debug "clear /morega/testapp"; }
    test_mode_file_lists=$(find /media/[ms][md][b-z]* -maxdepth 1 -type f -name "[Gg][Oo][Pp][Rr][Oo][Tt][Rr][Aa][Nn][Ss][Cc][Oo][Dd][Ee][Rr][Tt][Ee][Ss][Tt][Tt][Rr][Ii][Gg][Gg][Ee][Rr].[Tt][Xx][Tt]" | head -n 1)
    if [ -n "${test_mode_file_lists}" ]; then
        echo "#System enter into TEST MODE ..."
	chip_id=$(get_version -i | grep "^Chip ID:" | cut -c 10-)
	log_dir=${test_mode_file_lists%/*}
	log_lists=$(find ${log_dir} -maxdepth 1 -type f -name ${chip_id}_*.log)
 	debug "#System enter into TEST MODE. chip_id=${chip_id},log_lists=${log_lists}"
	if [ ! -n "${log_lists}" ]; then
	    date_now=$(date +"%Y%m%d_%H%M%S")
	    LOG_NAME=${log_dir}/${chip_id}_${date_now}.log
	    echo "Date:${date_now}" > ${LOG_NAME} && debug "Write Date to log file:${LOG_NAME}"
	    get_version >> ${LOG_NAME} && debug "Write get_version info to log file:${LOG_NAME}"
	    if [ -f ${TEST_TAR_FILE} ] || [ -f ${log_dir}/testapp.tar ]; then
		if [ -f ${log_dir}/testapp.tar ]; then
		    tar -x -f ${log_dir}/testapp.tar -C /morega && debug "untar ${log_dir}/testapp.tar"
		else
		    tar -x -f ${TEST_TAR_FILE} -C /morega && debug "untar ${TEST_TAR_FILE}"
		fi
		cd /morega/testapp && debug "run testapp_init.sh"
            /home/overheat_protection/get_overheat_status.sh "test_mode" &
            ./testapp_init.sh ${LOG_NAME}
	        sleep 30
	        reboot
	    fi
	fi
    fi
}

create_root_links()
{
    ln -s /mnt/moregafw/webadmin /root/webadmin
    ln -s /mnt/moregafw/www /root/www
    ln -s /mnt/moregafw/stubes_main /root/stubes_main
    ln -s /mnt/moregafw/config.xml /root/config.xml
    ln -s /mnt/moregafw/BlankScreen.ts /root/BlankScreen.ts
    ln -s /mnt/moregafw/settings.json.gz /root/settings.json.gz
}

    echo "morega_init.sh ..."
    create_root_links
    lsmod  | grep ^xcdrv
    if [ $? -ne 0 ] && [ -f /mnt/moregafw/xc6drv/rc.xcode6 ]; then
        cd /mnt/moregafw/xc6drv/
    	./rc.xcode6
    fi
    check_test_mode
    /home/overheat_protection/get_overheat_status.sh "stubes_main_mode" &
    if [ -f /mnt/moregafw/update/upgrade_NOR.sh ]; then
      echo "disable auto upgrade NOR image for now"
      #/mnt/moregafw/update/upgrade_NOR.sh
    fi
    cd /root
