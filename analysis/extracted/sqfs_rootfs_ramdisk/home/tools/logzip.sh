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

DEBUG_LOG=/system/1210sheppard_debug.log
VERBOSE=0

debug ()
{
    if [ ${VERBOSE} -eq 1 ]; then
	echo "LOGZIP: $@" | tee -a ${DEBUG_LOG}
    else
	echo "$@"
    fi
}

[ -f ${DEBUG_LOG} ] && VERBOSE=1
debug  "Rename old morega.log.?/??.gz files to new format..."
FILES1=/system/.debugLog/morega.log.[0-9].gz
FILES2=/system/.debugLog/morega.log.[1-3][0-9].gz
for f in $FILES1 $FILES2
do
    if [ -f ${f} ]; then
        debug  "Found old log file $f..."
        filestr=`stat -c %y $f | sed 's/-//g' | sed 's/ /-/g' | sed 's/://g' | cut -d. -f1`
        debug  "the time stamp of $f is $filestr..."
        mv $f /system/.debugLog/morega.log.$filestr.gz
    fi
done

debug  "kernel log"
debug  "Add reboot info to log file..."
get_version > /dev/kmsg

debug  "Start USB hard drive idle spin down..."
/sbin/hd-idle.sh 1800 &

debug  "start monitoring log files..."
debug  "seconds"
PERIOD=600
debug  "files"
LOGMAX=30
debug  "kernel max log file numbers"
SYSTEMLOGMAX=40
while :
do
    debug  "main_dongle log"
    FILES=/system/.debugLog/morega.log.[0-9][0-9][0-9][0-9][0-9][0-9][0-9][0-9]-[0-9][0-9][0-9][0-9][0-9][0-9]
    for f in $FILES
    do
 	if [ -f ${f} ]; then
            debug  "Found uncompressed log file $f, gzip it..."
            get_version >> $f
            debug  "" >> $f
            gzip -9 -f $f

	    fileTotal=`ls -l /system/.debugLog/morega.log.*-*.gz 2>&1 | wc -l`
	    while [ $fileTotal -gt $LOGMAX ]; do
		oldfile=`ls -l /system/.debugLog/morega.log.*-*.gz | head -n 1 | cut -f 4 -d /`
		debug  "remove the oldest file $oldfile..."
		rm -rf /system/.debugLog/$oldfile
		fileTotal=`ls -l /system/.debugLog/morega.log.*-*.gz | wc -l`
		debug  "Now the total number of log gz files is $fileTotal."
	    done
	fi
    done

    debug  "kernel log"
    SYSTEMLOG=/system/.debugLog/syslog.log.0
    if [ -f $SYSTEMLOG ]; then 
	debug  "Found uncompressed log file $SYSTEMLOG, gzip it..."
            get_version >> $SYSTEMLOG
            debug  "" >> $SYSTEMLOG
	    SYSTEMDATE=/system/.debugLog/syslog.log.`date '+%Y%m%d-%H%M'`
	    mv $SYSTEMLOG $SYSTEMDATE
            gzip -9 -f $SYSTEMDATE
	    chmod 777 $SYSTEMDATE.gz	
    fi
    fileTotal=`ls -l /system/.debugLog/syslog.log.*-*.gz 2>&1 | wc -l`
    debug  "debug  'Total number of log gz files is $fileTotal.'"
    while [ $fileTotal -gt $SYSTEMLOGMAX ]; do
       oldfile=`ls -l /system/.debugLog/syslog.log.*-*.gz | head -n 1 | cut -f 4 -d /`
        debug  "debug  'remove the oldest file $oldfile'"
        rm -rf /system/.debugLog/$oldfile
        fileTotal=`ls -l /system/.debugLog/syslog.log.*-*.gz | wc -l`
        debug  "debug  'Now the total number of log gz files is $fileTotal.'"
    done

    debug  "Clear core dump files..."
    ls -dt1 /system/Crash_CoreDump/core* | tail -n +11 | xargs rm -rf

    sleep $PERIOD       
done

