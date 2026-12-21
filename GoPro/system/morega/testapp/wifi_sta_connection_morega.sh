#!/bin/sh


if [ "$#" == 0 ]; then
                echo "Please enter SSID and frequency (MHz)"
                exit 0
fi

if [ "$#" == 1 ]; then
        echo "Please enter frequency (MHz)"
fi


/bin/ps -e | /bin/grep 'udhcpc -i wlan0' | /bin/grep -v 'grep' | /usr/bin/awk '{ print $1}' | /usr/bin/xargs kill -9

/bin/ps -e | /bin/grep 'wpa_supplicant -i wlan0' | /bin/grep -v 'grep' | /usr/bin/awk '{print $1}' | /usr/bin/xargs kill -9

/bin/sleep 1


/usr/local/sbin/wpa_supplicant -i wlan0 -Dnl80211 -c /root/wpa_supplicant.conf &


while [ 1 ]
do
    /bin/sleep 1
    supplicant=`wpa_cli -i wlan0 ping | grep "PONG" | sed 's/ *//g'`
    if [ "$supplicant" == "PONG" ]; then
        break
    fi
done

wpa_cli -i wlan0 disable_network 0
wpa_cli -i wlan0 remove_network 0
wpa_cli -i wlan0 add_network
wpa_cli -i wlan0 set_network 0 ssid \"$1\"
wpa_cli -i wlan0 set_network 0 key_mgmt NONE
if [ "$2" != "" ]; then
	wpa_cli -i wlan0 set_network 0 frequency $2

fi
wpa_cli -i wlan0 enable_network 0

while [ 1 ]
do
    /bin/sleep 1
    wpa_state=`wpa_cli -i wlan0 status | grep "wpa_state=" | sed 's/wpa_state=//g' | sed 's/ *//g'`
    if [ "$wpa_state" == "COMPLETED" ]; then
        break
    fi
done


#/sbin/udhcpc -i wlan0 -b

if [ "$3" == "" ]; then
	server_ip=`/sbin/udhcpc -i wlan0 -b | grep "adding dns" | sed 's/adding dns *//g' | sed 's/ *//g'`
else
	server_ip=$3
	if [ "$4" == "" ]; then
		echo "Please enter DUT IP."
		exit 0
	else
		ifconfig wlan0 $4 netmask 255.255.255.0
	fi
fi

loss_rate=`ping -c 3 $server_ip | grep "packet loss" | sed 's/^.*received, *//g' | sed 's/%.*$//g'`

if [ "$loss_rate" == "100" ]; then
    echo "No WiFi connection"
else
    echo "WiFi is connected."
fi
