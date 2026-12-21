#!/bin/sh

PROG=`basename $0`

while true; do
	echo "0, 1000, 0, 0" > /sys/class/led_status_set/status_set
	usleep 100
	echo "1, 1000, 0, 0" > /sys/class/led_status_set/status_set
	usleep 100
	echo "2, 1000, 0, 0" > /sys/class/led_status_set/status_set
	usleep 100
	echo "3, 1000, 0, 0" > /sys/class/led_status_set/status_set
	usleep 100
	echo "4, 1000, 0, 0" > /sys/class/led_status_set/status_set
	usleep 100
	echo "5, 1000, 0, 0" > /sys/class/led_status_set/status_set
	usleep 100
	echo "6, 1000, 0, 0" > /sys/class/led_status_set/status_set
	usleep 100
	echo "7, 1000, 0, 0" > /sys/class/led_status_set/status_set
	usleep 100
	
	usleep 500000
	
	echo "0, 0, 1000, 0" > /sys/class/led_status_set/status_set
	usleep 100
	echo "1, 0, 1000, 0" > /sys/class/led_status_set/status_set
	usleep 100
	echo "2, 0, 1000, 0" > /sys/class/led_status_set/status_set
	usleep 100
	echo "3, 0, 1000, 0" > /sys/class/led_status_set/status_set
	usleep 100
	echo "4, 0, 1000, 0" > /sys/class/led_status_set/status_set
	usleep 100
	echo "5, 0, 1000, 0" > /sys/class/led_status_set/status_set
	usleep 100
	echo "6, 0, 1000, 0" > /sys/class/led_status_set/status_set
	usleep 100
	echo "7, 0, 1000, 0" > /sys/class/led_status_set/status_set
	usleep 100
	
	echo "$PROG: OK"
done
