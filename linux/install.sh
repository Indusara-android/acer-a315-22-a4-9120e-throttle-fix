#!/usr/bin/env bash
set -euo pipefail

if [ "$(id -u)" -ne 0 ]; then
  echo "Please run as root: sudo ./install.sh"
  exit 1
fi

for cmd in rdmsr wrmsr python3 modprobe systemctl; do
  if ! command -v "$cmd" >/dev/null 2>&1; then
    echo "Missing required command: $cmd (install msr-tools and python3)"
    exit 1
  fi
done

if [ -r /sys/kernel/security/lockdown ] && ! grep -q '\[none\]' /sys/kernel/security/lockdown; then
  echo "Error: Kernel lockdown is active ($(cat /sys/kernel/security/lockdown))."
  echo "Disable Secure Boot or set lockdown=none before using wrmsr."
  exit 1
fi

modprobe msr
[ -w /sys/module/msr/parameters/allow_writes ] && echo on > /sys/module/msr/parameters/allow_writes

P0_HEX="$(rdmsr -0 -x 0xC0010068)"
P1_HEX="$(rdmsr -0 -x 0xC0010069)"
P2_HEX="$(rdmsr -0 -x 0xC001006A)"
P3_HEX="$(rdmsr -0 -x 0xC001006B)"

BACKUP_FILE="/etc/a4-lock1500-orig.conf"
if [ ! -f "$BACKUP_FILE" ]; then
  cat > "$BACKUP_FILE" <<EOF
P0_ORIG=0x${P0_HEX}
P1_ORIG=0x${P1_HEX}
P2_ORIG=0x${P2_HEX}
P3_ORIG=0x${P3_HEX}
EOF
  echo "Saved original stock MSRs to $BACKUP_FILE"
else
  # Always patch from original upper bits if re-running
  # shellcheck disable=SC1090
  . "$BACKUP_FILE"
  P0_HEX="${P0_ORIG#0x}"
  P1_HEX="${P1_ORIG#0x}"
  P2_HEX="${P2_ORIG#0x}"
  P3_HEX="${P3_ORIG#0x}"
fi

read -r NEW_P1 NEW_P2 NEW_P3 < <(
  python3 - "$P0_HEX" "$P1_HEX" "$P2_HEX" "$P3_HEX" <<'PY'
import sys
p0 = int(sys.argv[1], 16) & 0x1FFFF
vals = [f"0x{(int(x, 16) & ~0x1FFFF) | p0:016x}" for x in sys.argv[2:]]
print(" ".join(vals))
PY
)

cat > /usr/local/sbin/a4-lock1500.sh <<EOF
#!/bin/sh
export PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin
modprobe msr
[ -w /sys/module/msr/parameters/allow_writes ] && echo on > /sys/module/msr/parameters/allow_writes
wrmsr -a 0xC0010069 ${NEW_P1}
wrmsr -a 0xC001006A ${NEW_P2}
wrmsr -a 0xC001006B ${NEW_P3}
EOF
chmod +x /usr/local/sbin/a4-lock1500.sh

cat > /etc/systemd/system/a4-lock1500.service <<'EOF'
[Unit]
Description=Lock AMD A4-9120e P1-P3 MSRs to P0 (1500 MHz)
After=multi-user.target

[Service]
Type=oneshot
ExecStart=/usr/local/sbin/a4-lock1500.sh
RemainAfterExit=yes

[Install]
WantedBy=multi-user.target
EOF

mkdir -p /usr/lib/systemd/system-sleep
cat > /usr/lib/systemd/system-sleep/a4-lock1500 <<'EOF'
#!/bin/sh
[ "$1" = "post" ] && /usr/local/sbin/a4-lock1500.sh
EOF
chmod +x /usr/lib/systemd/system-sleep/a4-lock1500

systemctl daemon-reload
systemctl enable --now a4-lock1500.service

echo "Done! Current MSRs:"
for r in 0xC0010068 0xC0010069 0xC001006A 0xC001006B; do
  echo "  $r: $(rdmsr -0 -x "$r")"
done
