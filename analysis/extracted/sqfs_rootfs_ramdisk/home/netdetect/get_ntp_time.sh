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

# "NTP Server List:"
# "time.windows.com		Microsoft Windows Server"
# "time.nrc.ca			National Research Council of Canada, Ottawa"
# "time.nist.gov			NCAR, Boulder, Colorado" 
# "nist1.aol-ca.truetime.com      TrueTime, AOL facility, Sunnyvale, CA"

NtpReturn=""
NtpSynced=0
SLEEP_GAP=30
ONEDAY=2880  #24x60x60/SLEEP_GAP
MINUTES_30=60
VERBOSE=1 #if VERBOSE=1, permanent enable it.  if VERBOSE=0, serial unlock key would enable it.VERBOSE=0
WIFI_DEBUG_LOG=/system/1210sheppard_debug.log

debug()
{
    [ ${VERBOSE} -eq 1 ] && echo "NTP_TIME: $@" >> ${WIFI_DEBUG_LOG}
}

# "get network date and time to linux system"
tryNtpConnect(){
    
    local NTPSITE=''
    for NTPSITE in "time.gopro.com" "time.windows.com" "time.nrc.ca" "time.nist.gov" "nist1.aol-ca.truetime.com"; do
        logger -s "tryNtpConnect(): try ${NTPSITE}"  
        NtpReturn=$(ntpclient -h ${NTPSITE} -s)
        if [ $? -eq 0 ]; then
	    if [ ${#NtpReturn} -gt 0 ]; then
                logger -s "`date`"
		NtpSynced=1
	 	NtpCounter=0
	        debug "Got time from ${NTPSITE}"
                return 0
 	    fi
        fi
    done
    debug "FAILED TO SYNC WITH ALL NTP SERVERS"
    logger -s "FATAL ERROR: FAILED TO SYNC WITH ALL NTP SERVERS" 
    logger -s "`date`" 
    return 1
}

# "put network time to linux system"
getTime(){
    echo "NIST, Gaithersburg, Maryland NTP Sync..."
    tryNtpConnect
    if [ $? -eq 0 ] && [ -d /system ]; then
        date '+%m%d%H%M%Y'  >  /system/ntplog.txt
	debug "Save time to /system/ntplog.txt" `date '+%m%d%H%M%Y'`
    fi
}

limit_log_size() {
    local logs_size=0
    logs_size=$(du -sc ${WIFI_DEBUG_LOG} | grep total | cut -f1)
    [ ${logs_size} -gt 8192 ] && { mv -f ${WIFI_DEBUG_LOG} ${WIFI_DEBUG_LOG}.bak; gzip -f ${WIFI_DEBUG_LOG}.bak; }  
}

dd if=/dev/mtdblock2 skip=$((0x10000/512)) count=1 2>/dev/null | head -c 11 | grep "^ST_DEBUG=ON" && VERBOSE=1
[ ${VERBOSE} -eq 1 ] && limit_log_size
while [ 1 ]; do
    if [ ${NtpSynced} -eq 0 ]; then
	checkip_eth0=`ifconfig | grep ^eth0 -A 1  | tail -n 1 | head -c 20 | tail -c 10`
	checkip_wifi=`ifconfig | grep ^wlan0 -A 1 | tail -n 1 | head -c 20 | tail -c 10`
        if [ "$checkip_eth0" == "inet addr:" ] || [ "$checkip_wifi" == "inet addr:" ]; then    
            getTime
	else
	    debug "Network not ready"
	fi
    else
	NtpCounter=$(( $NtpCounter + 1 ))
	if [  ${NtpCounter} -gt ${ONEDAY} ]; then
	    debug "One day reached, sync time"
	    NtpSynced=0
	    [ ${VERBOSE} -eq 1 ] && limit_log_size
	fi
	temp=$((NtpCounter%(${MINUTES_30}+1)))
	if [ ${temp} -eq ${MINUTES_30} ]; then
	    debug "Sync time to /system/ntplog.txt" `date '+%m%d%H%M%Y'`
	    date '+%m%d%H%M%Y'  >  /system/ntplog.txt
	fi
    fi
    sleep ${SLEEP_GAP}
done
