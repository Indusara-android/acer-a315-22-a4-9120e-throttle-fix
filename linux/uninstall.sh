#!/usr/bin/env bash
set -euo pipefail

if [ "$(id -u)" -ne 0 ]; then
  echo "Please run as root: sudo ./uninstall.sh"
  exit 1
fi

systemctl disable --now a4-lock1500.service 2>/dev/null || true
rm -f /etc/systemd/system/a4-lock1500.service \
      /usr/lib/systemd/system-sleep/a4-lock1500 \
      /usr/local/sbin/a4-lock1500.sh
systemctl daemon-reload

BACKUP_FILE="/etc/a4-lock1500-orig.conf"
if [ -f "$BACKUP_FILE" ]; then
  # shellcheck disable=SC1090
  . "$BACKUP_FILE"
  modprobe msr
  [ -w /sys/module/msr/parameters/allow_writes ] && echo on > /sys/module/msr/parameters/allow_writes
  wrmsr -a 0xC0010069 "$P1_ORIG"
  wrmsr -a 0xC001006A "$P2_ORIG"
  wrmsr -a 0xC001006B "$P3_ORIG"
  rm -f "$BACKUP_FILE"
  echo "Restored original stock P1-P3 MSRs and removed service."
else
  echo "Removed service and scripts. Reboot to restore stock MSRs."
fi
