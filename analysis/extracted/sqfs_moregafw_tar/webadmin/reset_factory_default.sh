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
usage="usage:  $(basename "$0")"

BASEDIR=$(dirname $0)
. "$BASEDIR/util.sh"

exitIfError "$BASEDIR/reset_network.sh"

#export SCRIPT_ROOT_DIR=/this/that
current_root=""
if [ -n "$SCRIPT_ROOT_DIR" ];then 
   current_root="$SCRIPT_ROOT_DIR"
fi

exitIfError "rm -rf $current_root/system/userConfig.xml"
exitIfError "rm -rf $current_root/system/.debugLog/morega.log.*"
exitIfError "rm -rf $current_root/system/.debugLog/syslog.log.*"
exitIfError "rm -rf $current_root/morega/*"
exitIfError "rm -rf $current_root/system/devicetoken.xml"
exitIfError "rm -rf $current_root/system/tasks/*"

echo "OK"
exit 0
