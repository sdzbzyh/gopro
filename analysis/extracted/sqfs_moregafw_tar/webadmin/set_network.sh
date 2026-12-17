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
usage="usage:  $(basename "$0") eth#|wifi [off IP MASK GATEWAY DNS1 DNS2] [on] -- program to set static ip address or enable DHCP.
where,
   eth#: ethernet interface
   IP: ip adress
   MASK: subnetwork mask
   GATEWAY: router ip
   DNS1: primary DNS
   DNS2: alternative DNS
e.g.
. set_network.sh eth0 off 192.168.0.71 255.255.240.0 192.168.0.4 10.0.1.5 10.0.1.9
usage: . $(basename "$0") proxy <http|https|ftp> <server name or IP> <port> [userid] [password] 
. set_network.sh proxy ftp www.msi.com 21 john morega123
usage: . $(basename "$0") proxy url <URL>
. set_network.sh proxy url http://www.msi.com/proxysample.html
usage: . $(basename "$0") sd <Search Domain server name or IP>
. set_network.sh sd msi.com

"

BASEDIR=$(dirname $0)
. "$BASEDIR/util.sh"

processEthernet()
{

  if [ $# -eq 1 ]; then
     output=`cat /etc/network/interfaces |grep "$1 inet dhcp"`
     ret_code=$?
     if [ $ret_code != 0 ]; then
       echo "dhcp=off"
     else
       echo "dhcp=on"
     fi
     exit 0
  fi

  case $2 in
   "on") 
     #echo "on"
     exitIfError /home/wifi/wifi_connect.sh --$1 \"ip=dhcp\" 2>&1
     ;;
   "off") 
     #echo "off"
     if [ $# -lt 5 ]; then
        echo "$usage"
        exit 2
     else
        exitIfError /home/wifi/wifi_connect.sh --$1 \"IP=$3 mask=$4 gateway=$5 dns1=$6 dns2=$7\" 2>&1
     fi 
     ;;
   *) 
     echo "$usage"
     ;;
  esac

}

processWifi()
{
  wifiStatus=`ifconfig | grep wlan0 -A 1`
  if [ -z "$wifiStatus" ]; then
    ret_code=101
    printf "Fail [%d]:wifi is off.\n" $ret_code
    exit $ret_code
  fi

  currentSSID=`wpa_cli -i wlan0 status | sed -n '/^ssid=/ s///p'`
  if [ -z "$currentSSID" ]; then
    ret_code=100
    printf "Fail [%d]:wifi is not connected.\n" $ret_code
    exit $ret_code
  fi

  if [ $# -eq 1 ]; then
     output=`/home/wifi/wifi_connect.sh -s | grep "IP=dhcp"`
     ret_code=$?
     if [ $ret_code != 0 ]; then
       echo "dhcp=off"
     else
       echo "dhcp=on"
     fi
     exit 0
  fi

  case $2 in
   "on")
     #echo "on"
     exitIfError /home/wifi/wifi_connect.sh -c --ssid \"$currentSSID\" --config \"ip=dhcp\" 2>&1
     ;;
   "off")
     #echo "off"
     if [ $# -lt 5 ]; then
        echo "$usage"
        exit 2
     else
        exitIfError /home/wifi/wifi_connect.sh -c --ssid \"$currentSSID\" --config \"IP=$3 mask=$4 gateway=$5 dns1=$6 dns2=$7\" 2>&1
     fi
     ;;
   *)
     echo "$usage"
     ;;
  esac

}

testoff()
{
 process eth0 off 192.168.0.71 255.255.240.0 192.168.0.4
}
teston()
{
 process eth0 on
}

processProxy()
{
  case $2 in
    http|https) if [ $# -le 5 ]; then
                  export $2_proxy="$2://$3:$4/";
                else
                  export $2_proxy="$2://$5:$6@$3:$4/";
                fi;;
    ftp) if [ $# -le 5 ]; then
           export $2_proxy="http://$3:$4/";
         else
           export $2_proxy="http://$5:$6@$3:$4/";
         fi;;
    url|URL)
        export http_proxy="$3";
        export https_proxy="$3";
        export ftp_proxy="$3";;
    *) echo "wrong value";;
  esac
}

processSearchDomain()
{
    local sd_file=/system/configs/resolv.conf
    local num=0
    sed '/^$/d' -i ${sd_file} #remove blank lines
    echo "search $2" >> ${sd_file};
    local sd_num=$(grep "search" ${sd_file} | wc -l)
    if [ ${sd_num} -gt 2 ]; then #max 2 search domains 
        local total_del_num=$((${sd_num}-2))
	for num in `seq ${total_del_num}`; do
	    local del_no=$(awk '{if($1=="search") print NR}' ${sd_file} | head -n 1)
	    sed -e "${del_no}d" -i ${sd_file}
	done
    fi
    sed '/^$/d' -i ${sd_file} #remove blank lines
    return 0
}

#testoff
#teston
file="/etc/init.d/rcS"

if [ $# -eq 0 ]; then
        echo "$usage"
        exit 2
fi 

case $1 in
  eth0|eth1) processEthernet "$@";;
  "wifi"|wlan0) processWifi "$@";;
  proxy|Proxy) processProxy "$@";;
  sd|SD) processSearchDomain "$@";;
  *) echo "Wrong parameter";;
esac

echo "OK"
