set -e
apt-get update -qq >/dev/null; apt-get install -y -qq systemd-repart erofs-utils libcryptsetup12 fdisk >/dev/null 2>&1
mkdir -p /b/src/usr/lib/extension-release.d /b/src/usr/bin /b/defs; cd /b
echo ID=_any > src/usr/lib/extension-release.d/extension-release.qaerofs
printf '#!/bin/sh\necho hello-from-erofs-sysext\n' > src/usr/bin/qa-hello; chmod 755 src/usr/bin/qa-hello
printf '[Partition]\nType=root\nFormat=erofs\nCopyFiles=/usr\nVerity=data\nVerityMatchKey=root\nMinimize=best\n' > defs/10-root.conf
printf '[Partition]\nType=root-verity\nVerity=hash\nVerityMatchKey=root\nMinimize=best\n' > defs/20-verity.conf
systemd-repart --definitions=defs --empty=create --size=auto --offline=yes --dry-run=no --root=src /out/qaerofs.sysext.raw
sfdisk -l /out/qaerofs.sysext.raw
