#!/bin/sh
# Called by udhcpc with the lease in the environment.
case "$1" in
deconfig) ifconfig $interface 0.0.0.0 ;;
bound|renew)
	ifconfig $interface $ip netmask $subnet
	for r in $router; do route add default gw $r dev $interface; break; done
	for d in $dns; do echo nameserver $d; done > /tmp/resolv.conf ;;
esac
