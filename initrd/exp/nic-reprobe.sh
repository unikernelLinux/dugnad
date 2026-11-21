#!/bin/bash
#
# Unbind and bind the NIC so that its driver makes queues and IRQ hints for
# the CPUs that are online now. Run from the console: the network goes down.

MAC=""
for var in $(cat /proc/cmdline); do
	case $var in
	MAC=*) MAC="${var#MAC=}" ;;
	esac
done
[ -n "${MAC}" ] || { echo "nic-reprobe: no MAC= on the command line" >&2; exit 1; }

find_inf() {
	/usr/bin/ip -o link | awk -F ': ' -vIGNORECASE=1 '!/link\/ieee802\.11/ && /'"$MAC"'/ { print $2 }'
}

INF=$(find_inf)
[ -n "${INF}" ] || { echo "nic-reprobe: no interface with MAC ${MAC}" >&2; exit 1; }
PCI_ADDR=$(basename $(readlink /sys/class/net/${INF}/device))
DRV=/sys/bus/pci/drivers/$(basename $(readlink /sys/class/net/${INF}/device/driver))

pkill dhclient
echo ${PCI_ADDR} > ${DRV}/unbind
echo ${PCI_ADDR} > ${DRV}/bind || exit 1

INF=""
for ((i = 0; i < 30; i++)); do
	INF=$(find_inf)
	[ -n "${INF}" ] && break
	sleep 1
done
[ -n "${INF}" ] || { echo "nic-reprobe: interface did not come back" >&2; exit 1; }

/usr/bin/ip link set ${INF} up
/usr/sbin/dhclient -1 -v ${INF} || exit 1
echo "nic-reprobe: ${INF} ${PCI_ADDR} $(/usr/bin/ip -4 -o addr show ${INF} | awk '{ print $4 }')"
