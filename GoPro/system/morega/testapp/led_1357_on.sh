#!/bin/sh

i=0
while [ $i -lt 8 ]; do
	(echo "$i, 0, 1000, 0" > /sys/class/led_status_set/status_set) &
	let i=i+1
done

usleep 1000

i=1
while [ $i -lt 8 ]; do
	(echo "$i, 1000, 0, 0" > /sys/class/led_status_set/status_set) &
	let i=i+2
done
