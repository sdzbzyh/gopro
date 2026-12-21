#!/bin/sh

log_file=$1
if [ -z "$log_file" ]; then
	log_file=/tmp/testapp_`date '+%Y%m%d'`.log
fi

log_dir=`dirname $log_file`
if [ -f ${log_dir}/testapp.tar ]; then
	echo -e "\nln -sf ${log_dir}/testapp.tar /tmp/testapp.tar\n"
	ln -sf ${log_dir}/testapp.tar /tmp/testapp.tar
	sync
else
	echo -e "\nln -sf /mnt/moregafw/testapp.tar /tmp/testapp.tar\n"
	ln -sf /mnt/moregafw/testapp.tar /tmp/testapp.tar
	sync
fi

DIR=`dirname $0`

echo
echo -n "testapp Version Info:"

cat $DIR/version.txt  | tee -a ${log_file}
echo "Log File Name:${log_file}"  | tee -a ${log_file}

#ps auwx              | tee -a ${log_file}
#echo                 | tee -a ${log_file}
#lsmod                | tee -a ${log_file}
#echo                 | tee -a ${log_file}
#cat /proc/partitions | tee -a ${log_file}
#echo                 | tee -a ${log_file}
#fdisk -l             | tee -a ${log_file}
#echo                 | tee -a ${log_file}
#cat /proc/mounts     | tee -a ${log_file}
#echo                 | tee -a ${log_file}
#df                   | tee -a ${log_file}
#echo                 | tee -a ${log_file}
#ifconfig             | tee -a ${log_file}
#echo                 | tee -a ${log_file}
#echo -e "WiFi Version = [ `dmesg | grep ar6004 | cut -d: -f2 | sed -e \"s/^[ ]*//g\"` ]\n" | tee -a ${log_file}

#NAMESERVER=`grep -w ^nameserver /etc/resolv.conf | awk '{print $2;}'`
#if [ -n "$NAMESERVER" ]; then
#	ping -c 3 $NAMESERVER | tee -a ${log_file}
#fi

#echo | tee -a ${log_file}

sh $DIR/led_0246_on.sh

sh $DIR/harddisk.sh | tee -a ${log_file}
sh $DIR/sd_card.sh  | tee -a ${log_file}
sh $DIR/usb20.sh  | tee -a ${log_file}
sh $DIR/usb30.sh  | tee -a ${log_file}
#sh $DIR/transcoder.sh  | tee -a ${log_file}

echo "testapp done"  | tee -a ${log_file}

/etc/init.d/S95morega stop
killall udhcpc sshd get_overheat_status.sh logzip.sh >/dev/null 2>&1
usleep 1000

ps auwx|grep -w telnetd|grep -vw grep || telnetd -l /bin/login
ifconfig eth0 192.168.0.100
usleep 1000
ping -c 1 192.168.0.10 2>/dev/null || ping -c 1 192.168.0.1 2>/dev/null
ifconfig

chmod +x $DIR/testapp_check
$DIR/testapp_check ${log_file}

echo -10 > /sys/class/reset/main_dongle_keepalive
