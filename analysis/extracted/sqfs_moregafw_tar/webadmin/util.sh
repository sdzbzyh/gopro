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
LOG_FILE="/tmp/util.log"
isInternal(){
  udevadm info --query=property --name=$1 | grep DEVPATH | grep "/usb" > /dev/null
  if [ $? -eq 0 ]; then
     echo "false"
  else
     echo "true"
  fi
  return 0
}

contains() {
    string="$1"
    substring="$2"
    if test "${string#*$substring}" != "$string"
    then
        return 0    # $substring is in $string
    else
        return 1    # $substring is not in $string
    fi
}

exitIfError() {
  #echo "--->\$$@"
  eval "$@ " 1> /dev/null 2> $LOG_FILE
  ret_code=$?
  if [ $ret_code != 0 ]; then
    output=`cat $LOG_FILE`
    if [ "${output#*Fail [}" != "$output" ]; then
       printf "$output\n" $ret_code
    else
       printf "Fail [%d]:$output\n" $ret_code
    fi
    printf "command: $@\n" $ret_code
    exit $ret_code
  fi
}

killSTubes(){
  kill `ps -ef | awk '/morega_init.sh/ {print $1}' | head -1` 2>/dev/null
  kill `ps -ef | awk '/stubes_main/ {print $1}' | head -1` 2>/dev/null
}
