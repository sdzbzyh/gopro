#!/bin/sh
#check USB hard drive every 3 minutes
SLEEP_SECONDS=180
SPIN_DOWN_SECONDS=1800
SYS_LOG=/system/.debugLog/syslog.log

# variables for each hard drive: mount_point, old_access_data, idle_seconds
# support maxmum 12 hard drives, can add more if needed later
sdx="sdb sdc sdd sde sdf sdg sdh sdi sdj sdk sdl sdm"
old_access_data_array="1 2 3 4 5 6 7 8 9 10 11 12"
idle_seconds_array="1 2 3 4 5 6 7 8 9 10 11 12"

spin_down_hd ()
{
    echo "The $1 is USB external hard drive, will check its status every 3 minutes."
    string="${sdx%$1*}"
    echo "The string is ${string}"
    string_num="$((${#string}/4 + 1))"
    echo "The string_num is ${string_num}"
    new_access_data=`cat /proc/diskstats | grep ${mount_point} | head -1 | grep -oE "[^\ ]+$"`
    echo "the current I/O time spending of $1 is ${new_access_data}."
    old_access_data=`echo ${old_access_data_array} | cut -d\  -f${string_num}`
    idle_seconds=`echo ${idle_seconds_array} | cut -d\  -f${string_num}`
    echo "The old_access_data of $1 is ${old_access_data}."
    if [ ${new_access_data} != ${old_access_data} ]; then
        old_access_data_array="${old_access_data_array/${old_access_data}/${new_access_data}}"
        idle_seconds_array="${idle_seconds_array/${idle_seconds}/${string_num}}"
        echo "old_access_data_array=${old_access_data_array}."
        echo "idle_seconds_array=${idle_seconds_array}."
    else
        new_idle_seconds=$((idle_seconds+${SLEEP_SECONDS}))
        echo "The new_idle_seconds is ${new_idle_seconds}."
        idle_seconds_array="${idle_seconds_array/${idle_seconds}/${new_idle_seconds}}"
        echo "idle_seconds_array=${idle_seconds_array}."
        if [ ${new_idle_seconds} -ge ${SPIN_DOWN_SECONDS} ]; then
            echo "2. new_idle_seconds >= SPIN_DOWN_SECONDS. Check if $1 already spin down."
            if `hdparm -C /dev/$1 | grep -q "standby" `; then
                echo "$1 is already stand by."
            else
                echo "$1 is not stand by, need spin down."
                hdparm -y /dev/$1
            fi
        fi
    fi
    if `hdparm -C /dev/$1 | grep -q "standby" `; then
        current_status=spin_down
    else
        current_status=active
    fi
    echo "the current status of $1 is ${current_status}."
    echo "`date` hd-status: The hard drive at $1 is ${current_status}, idled for ${new_idle_seconds} seconds." >> ${SYS_LOG}
}

echo "Start hd-idle.sh..."
while :
do
  echo "1. Find the USB external hard drive..."
  sd_count=`fdisk -l | grep "Disk /dev/sd" | grep -v "contain a valid partition table" | wc -l`
  echo "The total sd* count is ${sd_count}."
  for mount_point in `fdisk -l | grep "Disk /dev/sd" | grep -v "contain a valid partition table" | cut -d/ -f3 | cut -d: -f1`
  do
    echo "the mount_point is ${mount_point}."
    if [ ${mount_point} != "sda" ]; then
      echo "Will process the mount_point ${mount_point}."
      USB_type=`cat /sys/block/${mount_point}/device/vendor`
      USB_type="$(echo -e "${USB_type}" | sed -e 's/[[:space:]]*$//')"
      echo "The USB_type of ${mount_point} is ${USB_type}."
      if [[ "$USB_type" == "USB" ]]; then
        echo "the ${mount_point} is USB key, will not spin down."
      else
        spin_down_hd ${mount_point}
      fi
    else
      echo "Will not process the mount_point ${mount_point}."
    fi
  done
  sleep ${SLEEP_SECONDS}
done                                

