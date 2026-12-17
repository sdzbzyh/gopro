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
usage="usage:  $(basename "$0") dev -- Executes HDD SMART test on a specified disk."

if [ $# -ne 1 ]; then
  echo "$usage"
  exit 2
fi 

cmnd="smartctl -a $1 2>&1"

output=$(eval $cmnd)
ret_code=$?
if [[ $ret_code -ne 0 && $ret_code -ne 4 ]]; then
  echo "This device is not supported: code=$ret_code."
else
  #display output when return code is 0 or 4.
  echo "$output"
fi

exit 0 
