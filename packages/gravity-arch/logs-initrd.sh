# Runs in the initramfs, beside everything else: nothing waits for it and it cannot stop the boot.
M=/run/archlogs-initrd
if [ "$1" = stop ]; then
	[ -e /run/archlogs-n ] && dmesg > "$M/boot-$(cat /run/archlogs-n)-1-kernel.txt" 2>&1
	umount $M; exit 0
fi
i=0
while [ ! -e /dev/disk/by-label/ARCHLOGS ]; do i=$((i+1)); [ $i -gt 600 ] && exit 0; sleep 0.2; done
modprobe vfat; mkdir -p $M
mount -t vfat -o sync,nodev,noexec /dev/disk/by-label/ARCHLOGS $M || exit 0
n=$(cat $M/count.txt 2>/dev/null); case $n in ''|*[!0-9]*) n=0;; esac
n=$((n+1)); echo $n > $M/count.txt; echo $n > /run/archlogs-n
rm -f $M/boot-$((n-8))-*.txt
echo "Linux started (boot $n)" > $M/stage.txt
while :; do
	dmesg > $M/boot-$n-1-kernel.txt 2>&1
	journalctl -b --no-pager -o short-monotonic > $M/boot-$n-2-initramfs.txt 2>&1
	sleep 2
done
