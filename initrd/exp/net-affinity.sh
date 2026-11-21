#!/bin/bash
#
# Give the NIC one queue per online CPU and bind each of its IRQs to one
# online CPU: the CPU in the driver's affinity hint when the hint names one
# online CPU (mlx5: on the node of the queue's memory), else round-robin.
# Run this after the set of online CPUs is final.
# Does nothing unless AFFINITY=1 is on the kernel command line.

MAC=""
AFFINITY=""
for var in $(cat /proc/cmdline); do
	case $var in
	MAC=*)      MAC="${var#MAC=}" ;;
	AFFINITY=*) AFFINITY="${var#AFFINITY=}" ;;
	esac
done

[[ ${AFFINITY} == 1 ]] || exit 0

if [ -n "${MAC}" ]; then
	INF=`/usr/bin/ip -o link | awk -F ': ' -vIGNORECASE=1 '!/link\/ieee802\.11/ && /'"$MAC"'/ { print $2 }'`
else
	INF="eth0"
fi

# CPU numbers can have gaps when CPUs are offline.
CPUS=()
IFS=, read -ra RANGES < /sys/devices/system/cpu/online
for r in "${RANGES[@]}"; do
	for ((c = ${r%-*}; c <= ${r#*-}; c++)); do
		CPUS+=($c)
	done
done
CPU_CNT=${#CPUS[@]}

# ethtool fails when the count is already correct, so check the result instead.
/usr/sbin/ethtool -L ${INF} combined ${CPU_CNT}
QUEUES=$(/usr/sbin/ethtool -l ${INF} | awk '/^Combined:/ { v = $2 } END { print v }')
if [[ ${QUEUES} != ${CPU_CNT} ]]; then
	echo "net-affinity: ${INF} has ${QUEUES} queues, want ${CPU_CNT}" >&2
	exit 1
fi

# Prints the CPU when the hex mask names exactly one CPU.
hint_cpu() {
	local IFS=, g v b i=0 cpu=""
	local -a groups=($1)
	for ((g = ${#groups[@]} - 1; g >= 0; g--, i++)); do
		v=$((16#${groups[g]}))
		if (( v == 0 )); then continue; fi
		if [[ -n $cpu ]] || (( v & (v - 1) )); then return 1; fi
		for ((b = 0; v > 1; v >>= 1, b++)); do :; done
		cpu=$((i * 32 + b))
	done
	[[ -n $cpu ]] && echo $cpu
}

PCI_ADDR=$(basename $(readlink /sys/class/net/${INF}/device))
CPU_IDX=0
HINTED=0
MAP=""
RET=0
for IRQ in $(grep ${PCI_ADDR} /proc/interrupts | cut -d ':' -f1); do
	CPU=$(hint_cpu "$(cat /proc/irq/${IRQ}/affinity_hint)")
	if [[ -n ${CPU} && " ${CPUS[*]} " == *" ${CPU} "* ]]; then
		((HINTED++))
	else
		CPU=${CPUS[$CPU_IDX]}
		((CPU_IDX++))
		if (( CPU_IDX >= CPU_CNT )); then
			CPU_IDX=0
		fi
	fi
	echo "${CPU}" > /proc/irq/${IRQ}/smp_affinity_list || RET=1
	MAP+=" ${IRQ}:${CPU}"
done

echo "net-affinity: irq:cpu${MAP}"
echo "net-affinity: ${INF} queues=${QUEUES} hinted=${HINTED} cpus=$(cat /sys/devices/system/cpu/online) ret=${RET}"
exit ${RET}
