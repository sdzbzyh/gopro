#!/bin/sh
##############################################################################
#    Copyright(c) 2014 by Morega Systems Inc. ALL RIGHTS RESERVED.
#    This Information is proprietary to Morega Systems Inc., Toronto,
#    Ontario (Morega) and MAY NOT be copied by any method or incorporated into
#    another program without the express written consent of Morega. This
#    Information or any portion thereof remains the property of Morega. The
#    Information contained herein is believed to be accurate and Morega
#    assumes no responsibility or liability for its use in any way and conveys
#    no license or title under any patent or copyright and makes no
#    representation or warranty that this Information is free from patent or
#    copyright infringement.
##############################################################################
#refer /etc/init.d/S91smb
#set -x

BASEDIR=$(dirname $0)
BINDIR="/usr/sbin"
. "$BASEDIR/util.sh"

usage="usage:  $(basename "$0") {start|stop}"

# Check that smb.conf exists.
if [ ! -f /etc/samba/smb.conf ]; then
  echo "Fail: no smb.conf."
  exit 0
fi

# Make directories.
mkdir -p /var/cache/samba
mkdir -p /var/log/samba
mkdir -p /var/lock/subsys

start( )
{
        exitIfError $BINDIR/smbd -D
        exitIfError $BINDIR/nmbd -D
        touch /var/lock/subsys/smb 
}

stop( )
{
        exitIfError kill `pidof smbd`
        rm -f /var/run/smbd.pid
        #there are 2 smbd processes, but no nmdb
        #exitIfError kill `pidof nmbd`
        kill `pidof nmbd` 2>/dev/null
        rm -f /var/run/nmbd.pid
        rm -f /var/lock/subsys/smb
}

case "$1" in
  start)
        start
        ;;
  stop)
        stop
        ;;
  *)
        echo "$usage"
        exit 1
esac

echo "OK"
exit 0 
