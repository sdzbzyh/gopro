#!/bin/sh

#/disk/xc6drv/rc.xcode6
if [ -z "`lsmod | grep -w xcdrv`" ]; then
	echo "Please load module xcdrv first."
	exit 1
fi

APP_DIR=/home/wifi

${APP_DIR}/test_gpio 46 3 0
${APP_DIR}/test_gpio 49 3 0
usleep 10000
${APP_DIR}/test_gpio 46 2 1
${APP_DIR}/test_gpio 49 2 1
usleep 10000
${APP_DIR}/test_gpio 46 2 0
${APP_DIR}/test_gpio 49 2 0
usleep 10000
${APP_DIR}/test_gpio 46 2 1
usleep 10000
${APP_DIR}/test_gpio 49 2 1

sleep 1

[ -d /root/MACs ] || mkdir /root/MACs
dd if=/dev/mtdblock2 of=/root/MACs/eth0tmac.bin bs=1 count=6 2>/dev/null
dd if=/dev/mtdblock2 of=/root/MACs/softmac.bin bs=1 skip=8 count=6 2>/dev/null
hexdump -C /dev/mtdblock2 -n 32 | grep ^00000010  | cut -d ' ' -f 2-8 | sed 's/[\ ]//g' > /root/MACs/ar3kbdaddr.pst

dd if=/dev/mtdblock2 of=/root/MACs/AP-SSID bs=1 skip=224 count=7 2>/dev/null
dd if=/dev/mtdblock2 of=/root/MACs/AP-PWD bs=1 skip=256 count=9 2>/dev/null

REG_DOMAIN=`${APP_DIR}/program_region_domain.sh -z | awk '{ print $2; }'`

/sbin/insmod /lib/modules/3.10.12/AR6004/compat.ko
/sbin/insmod /lib/modules/3.10.12/AR6004/cfg80211.ko

if [ -z "${REG_DOMAIN}" ]; then
	/sbin/insmod /lib/modules/3.10.12/AR6004/ath6kl_usb.ko debug_quirks=0x800220
else
	echo "REG_DOMAIN=[${REG_DOMAIN}]"
	/sbin/insmod /lib/modules/3.10.12/AR6004/ath6kl_usb.ko debug_quirks=0x800220 reg_domain=0x${REG_DOMAIN}
fi

sleep 1
