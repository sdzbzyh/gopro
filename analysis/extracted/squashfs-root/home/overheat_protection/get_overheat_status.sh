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

SPI_DEV=/dev/mtdblock2
IMG_DEVICE=/dev/sda
DISK_TEMP_ERROR=70
DISK_TEMP_WARNING_ON=63
DISK_TEMP_WARNING_OFF=58
BOARD_TEMP_ERROR=80
BOARD_TEMP_WARNING_ON=70
BOARD_TEMP_WARNING_OFF=65
CHIP_TEMP_ERROR=110
CHIP_TEMP_WARNING_ON=100
CHIP_TEMP_WARNING_OFF=95

#5 minutes in seconds.
STUBES_MAIN_START_INTERNAL=600
MONITOR_INTERVAL=5
SOCKET_PID=""
ST_MAIN_PID=""
WATCHDOG_SYS_NAME=/sys/class/reset/main_dongle_keepalive
WATCHDOG_INTERVAL=60
MOREGA_MAIN=0

# job info
JOBS=''

update_jobs()
{
  JOBS=''
  if [ -f /system/.debugLog/morega.log ]; then
    info=$(tail -n 100 /system/.debugLog/morega.log | grep RUNNING_JOBS | tail -1)
    JOBS=$(echo "$info" | cut -d "[" -f3 | cut -d "]" -f1)
    if [ "$JOBS" ]; then
      tstamp=$(echo "$info" | awk -F' ' '{print $1}' | cut -c 1-10)
      jobtime=$(date -d @$tstamp +'%d:%H:%M:%S')
      JOBS="Job:$jobtime $JOBS"
    fi
  fi
}


validate_value()
{
    value=$1
    if [ -z "${value}" ] || [ "${value}" -lt -20 ] || [ "${value}" -gt 120 ]; then
        logger -s "reboot for invalid temperature ${value}C"
        if [ ! -f /morega/disable_overheat.sh ]; then
          hdparm -S5 ${IMG_DEVICE}
          echo "ST_OVERHEAT=YES"  | dd of=${SPI_DEV} bs=1 seek=$((0x10020)) count=16 2>/dev/null
        fi
        reboot
    elif [ "${value}" -lt -0 ]; then
        #return value from function cannot be less than 0, so here I just set it to 0;
        return 0
    else
        return "${value}"
    fi
}

read_temp_board()
{
    command -v get_board_tempture >/dev/null
    if [ $? -eq 0 ]; then
        get_board_tempture >/dev/null
        boardTemp=$(echo $? | awk '{printf "%d",$0}')
        validate_value "${boardTemp}"
        return $?
    else
        return 0
    fi
    
}

read_temp_chip()
{
    command -v boxdiag >/dev/null
    if [ $? -eq 0 ]; then
        value=$(echo -e "chiptemp\r\nquit" | boxdiag | grep "Temperature" | awk -F "Xcode Temperature:" '{printf "%d",$2}')
	[ -n "${value}" ] || return 0
        validate_value "${value}"
        return $?
    else
        return 0
    fi
}

read_temp_disk()
{
    HDD_TEMP=$(get_disk_temp ${IMG_DEVICE})
    [ -n "${HDD_TEMP}" ] || return 0
    validate_value "${HDD_TEMP}"
    return $?
}

enter_active_sleep_mode()
{
   devmem 0xffee0010 32 0
   devmem 0xffef6400 32 30000
   echo mem > /sys/power/state
}

start_stubes_main()
{
    cd /root
    if [ -f /morega/morega_main.sh ]; then
	if [ "${MOREGA_MAIN}" = "0" ]; then
            logger -s " >>> call /morega/morega_main.sh >>> "
            /morega/morega_main.sh
	    MOREGA_MAIN=1
	    logger -s " <<<  /morega/morega_main.sh <<< "
	else
	    logger -s " ============ /morega/morega_main.sh called =========="
	fi
    elif [ -f ./stubes_main ]; then
      if [ -z "${ST_MAIN_PID}" ] || [ ! -e /proc/${ST_MAIN_PID} ]; then
        export morega_debug='CXcI2c=FATAL;CXcBase=WARN;CXc5WatchDogDriver=WARN;pipeline_th=ERROR;CAvInterleavingPolicy=ERROR;CStreamConnector=ERROR;   CDefaultFileSystem=INFO;http_outgoing_request=WARN'
        export WATCHDOG=1
        sleep 3
        logger -s " >>> start stubes_main >>> "
        ( cd /root; ./stubes_main ) &
	ST_MAIN_PID=$!
        logger -s " <<<  start stubes_main done <<< "
      fi
    else
        logger -s " ============ no main application available =========="
    fi
}

test_mode_loop()
{
    while true; do
        read_temp_disk
        diskTemp=$?
        read_temp_board
        boardTemp=$?
        read_temp_chip
        chipTemp=$?
        logger -s "${diskTemp}:${boardTemp}:${chipTemp}"
        if [ ${diskTemp} -gt ${DISK_TEMP_ERROR} ] || [ ${boardTemp} -gt ${BOARD_TEMP_ERROR} ] || [ ${chipTemp} -gt ${CHIP_TEMP_ERROR} ]; then
            logger -s "${diskTemp}:${boardTemp}:${chipTemp} enter active sleep mode..."
            enter_active_sleep_mode
        else
            sleep ${MONITOR_INTERVAL}
        fi
    done
}

stubes_main_mode_loop() 
{
    while true; do
        read_temp_disk
        diskTemp=$?
        read_temp_board
        boardTemp=$?
        read_temp_chip
        chipTemp=$?
	SOCKET_PID=""
        update_jobs
        logger -s "Temperature Info: ${diskTemp}:${boardTemp}:${chipTemp}:${ST_MAIN_PID}::$JOBS"
        if [ ${diskTemp} -gt ${DISK_TEMP_ERROR} ] || [ ${boardTemp} -gt ${BOARD_TEMP_ERROR} ] || [ ${chipTemp} -gt ${CHIP_TEMP_ERROR} ]; then
          logger -s  "Overheat Error, try to disable watchdog and put device in sleep for 30 seconds"
          if [ ! -f /morega/disable_overheat.sh ]; then
            ( [ -e /root/devevents ] && socket tcp /root/devevents  "OverHeat Error, xc=${chipTemp}, board=${boardTemp}, hd=${diskTemp}" )&
	    SOCKET_PID=$!
	    echo -1 > ${WATCHDOG_SYS_NAME}
            enter_active_sleep_mode
          else
            logger -s  "Overheat Error, continue runs due to disable_overheat.sh..."
          fi
        elif [ ${diskTemp} -ge ${DISK_TEMP_WARNING_ON} ] || [ ${boardTemp} -ge ${BOARD_TEMP_WARNING_ON} ] || [ ${chipTemp} -ge ${CHIP_TEMP_WARNING_ON} ]; then
          logger -s "Overheat Warning, sending message to /root/devevents"
          ( [ -e /root/devevents ] && socket tcp /root/devevents  "OverHeat Warning, xc=${chipTemp}, board=${boardTemp}, hd=${diskTemp}" )&
	  SOCKET_PID=$!
        elif [ ${diskTemp} -lt ${DISK_TEMP_WARNING_OFF} ] && [ ${boardTemp} -lt ${BOARD_TEMP_WARNING_OFF} ] && [ ${chipTemp} -lt ${CHIP_TEMP_WARNING_OFF} ]; then
          #will try to restart stubes_main if all temperature are lower than low threshhold.
          start_stubes_main
          ( [ -e /root/devevents ] && socket tcp /root/devevents  "OverHeat Off, xc=${chipTemp}, board=${boardTemp}, hd=${diskTemp}" )&
  	  SOCKET_PID=$!
          logger -s "Cool now"
        else
          logger -s "Waiting system to cooldown..."
        fi
        sleep ${MONITOR_INTERVAL}
        if [ ! -z "${SOCKET_PID}" ] && [ -e /proc/${SOCKET_PID} ]; then
            kill ${SOCKET_PID} &>/dev/null
            logger -s "Same socket command stuck for one seconds, this should not happen anyway"
        fi
        echo ${WATCHDOG_INTERVAL} > ${WATCHDOG_SYS_NAME}
	
	if [ -f /morega/disable_overheat.sh ]; then
	   logger -s  "disable_overheat.sh: start stubes_main regardless..."
	   start_stubes_main
	fi
    done
}


reset_overhead_flag()
{
local flag=""
    flag=$(dd if=${SPI_DEV} bs=1 skip=$((0x10020)) count=16 2>/dev/null)
    if [ "${flag}" = "ST_OVERHEAT=YES" ]; then
	echo "ST_OVERHEAT=NO"  | dd of=${SPI_DEV} bs=1 seek=$((0x10020)) count=16 2>/dev/null
    fi
}

reset_overhead_flag
case "$1" in
  test_mode)
	test_mode_loop
	;;
  stubes_main_mode)
    stubes_main_mode_loop
	;;
  *)
	echo "Usage: $0 {test_mode|stubes_main_mode}"
	exit 1
esac
