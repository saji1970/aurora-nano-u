#!/bin/sh
# Mobile data: while the modem's network adapter has a link, keep an address on it.
# Its name depends on the modem: usb0, eth0 or wwan0. Many adapters report a link
# from the start, so wait until the assistant has opened the data link as well.
linked() { c=0; read c < /sys/class/net/$i/carrier; [ "$c" = 1 ] && [ -e /tmp/data-open ]; }
while :; do
	for i in $(ls /sys/class/net); do
		[ $i = lo ] && continue
		ifconfig $i up
		linked || continue
		udhcpc -f -t 5 -T 1 -A 2 -i $i -s /bin/netup &
		while linked; do sleep 2; done
		kill $!; wait $!
		ifconfig $i 0.0.0.0
	done
	sleep 0.2
done > /dev/null 2>&1
