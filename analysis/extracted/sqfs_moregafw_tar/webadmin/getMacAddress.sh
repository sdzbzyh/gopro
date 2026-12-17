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
BASEDIR=$(dirname $0)
. "$BASEDIR/util.sh"

# Check that conf exists.
conf="/lib/firmware/ar3k/1020201/ar3kbdaddr.pst"
if [ ! -f $conf ]; then
  echo "Fail: no MAC address file."
  exit 1
fi
cat $conf
exit 0
