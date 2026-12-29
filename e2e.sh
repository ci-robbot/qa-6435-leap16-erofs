#!/bin/bash
# usage: e2e.sh ARM ; expects out/*.iso, id key
set -u
ARM=$1; ISO=$(ls out/*.iso | head -1); mkdir -p proof
cp /usr/share/OVMF/OVMF_VARS_4M.fd vars.fd; qemu-img create -q -f qcow2 disk.qcow2 40G
Q="qemu-system-x86_64 -accel kvm -cpu host -M q35 -m 6G -smp 4 -display none -vga std -drive if=pflash,format=raw,readonly=on,file=/usr/share/OVMF/OVMF_CODE_4M.fd -drive if=pflash,format=raw,file=vars.fd -drive if=virtio,file=disk.qcow2 -nic user,model=virtio-net-pci,hostfwd=tcp:127.0.0.1:2222-:22"
S="ssh -i id -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o LogLevel=ERROR -o ConnectTimeout=5 -o BatchMode=yes -p 2222 kairos@127.0.0.1"
shot(){ python3 - "$1" <<'P'
import socket,json,sys,time
s=socket.socket(socket.AF_UNIX);s.connect("qmp.sock");f=s.makefile("rw");f.readline()
for c in ({"execute":"qmp_capabilities"},{"execute":"screendump","arguments":{"filename":sys.argv[1]}}):
    f.write(json.dumps(c)+"\n");f.flush();f.readline()
time.sleep(1)
P
}
echo "== install $(date -u +%T)"
$Q -cdrom $ISO -boot d -serial file:proof/install-serial.log -qmp unix:qmp.sock,server,nowait & P=$!
for i in $(seq 90); do kill -0 $P 2>/dev/null || break; sleep 10; [ $((i%6)) = 0 ] && shot proof/install.ppm; done
if kill -0 $P 2>/dev/null; then echo "install did not power off"; $S 'sudo journalctl -b --no-pager | tail -100'; kill $P; exit 1; fi
echo "== installed $(date -u +%T)"
$Q -serial file:proof/boot-serial.log -qmp unix:qmp.sock,server,nowait & P=$!
(cd /tmp/srv && exec python3 -m http.server 8099 --bind 127.0.0.1 >/dev/null 2>&1) & H=$!
up(){ for i in $(seq 60); do $S true 2>/dev/null && return 0; sleep 4; done; echo "no ssh"; shot proof/nossh.ppm; return 1; }
up || { kill $P $H; exit 1; }
state(){ $S 'sudo sh -s' <<'G'
echo "boot_id $(cat /proc/sys/kernel/random/boot_id)"; . /etc/os-release; echo "$PRETTY_NAME"; uname -r
grep -E 'KAIROS_(INIT_VERSION|VERSION|FLAVOR|FLAVOR_RELEASE)=' /etc/kairos-release
kairos-agent state get boot 2>&1; echo
rpm -q kernel-default kernel-default-extra
find /lib/modules /usr/lib/modules -name 'erofs.ko*' | sort -u
modprobe erofs; echo "modprobe erofs rc=$?"; grep -w erofs /proc/filesystems || echo "erofs NOT in /proc/filesystems"
echo "-- service"; systemctl is-active systemd-sysext; systemctl show systemd-sysext -p Result -p ExecMainStatus
env $(systemctl show systemd-sysext -p Environment --value) systemd-sysext status --no-pager
journalctl -b -u systemd-sysext --no-pager -o cat | tail -15
findmnt -t erofs || echo "no erofs mounts"; dmesg | grep -i erofs | tail -5
echo "-- payload"; command -v qa-hello && qa-hello || echo "qa-hello NOT available"
echo "-- failed units"; systemctl --failed --no-legend --no-pager
G
}
echo "== first boot"; state | tee proof/1-first-boot.txt
echo "== sysext install"
$S 'sudo kairos-agent sysext install http://10.0.2.2:8099/qaerofs.sysext.raw; echo "install rc=$?"; sudo kairos-agent sysext enable --active --now qaerofs; echo "enable rc=$?"; sudo kairos-agent sysext list --active' 2>&1 | tee proof/2-sysext.txt
state | tee proof/3-after-enable.txt
echo "== reboot"; ob=$($S cat /proc/sys/kernel/random/boot_id); $S 'sudo systemctl reboot' ; sleep 15
for i in $(seq 60); do nb=$($S cat /proc/sys/kernel/random/boot_id 2>/dev/null); [ -n "$nb" ] && [ "$nb" != "$ob" ] && break; sleep 4; done
[ -n "$nb" ] && [ "$nb" != "$ob" ] || echo "REBOOT NOT CONFIRMED"
sleep 10; state | tee proof/4-after-reboot.txt; shot proof/final.ppm
kill $P $H; exit 0
