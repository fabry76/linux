#!/usr/bin/env bash
set -euo pipefail
shopt -s nullglob

###############################################
# Options (default: all off)
#   WITH_USB=1  -> block usb-storage (no USB drives!)
#   WITH_PKGS=1 -> install arch-audit (PKGS-7320 / PKGS-7398)
# Example: sudo WITH_PKGS=1 ./hard_arch.sh
###############################################
WITH_USB="${WITH_USB:-0}"
WITH_PKGS="${WITH_PKGS:-0}"

###############################################
# Root check
###############################################
if [ "$EUID" -ne 0 ]; then
  echo "Run as root (sudo)"
  exit 1
fi

###############################################
# Function
###############################################
write_if_changed() {
  local file="$1"
  local content="$2"

  if [ -f "$file" ] && printf "%s" "$content" | cmp -s - "$file"; then
    return 0
  fi

  mkdir -p "$(dirname "$file")"
  printf "%s" "$content" > "$file"
}

###############################################
# Kernel Hardening (sysctl)
# Note: per-interface rp_filter is not needed,
# the effective value is the max of "all" and the interface.
###############################################
write_if_changed /etc/sysctl.d/99-hardening.conf "$(cat << 'EOF'
kernel.kptr_restrict = 2
kernel.sysrq = 176
kernel.dmesg_restrict = 1
kernel.kexec_load_disabled = 1
kernel.yama.ptrace_scope = 1
kernel.unprivileged_bpf_disabled = 1
dev.tty.ldisc_autoload = 0

net.core.bpf_jit_harden = 2

net.ipv4.conf.all.rp_filter = 1
net.ipv4.conf.default.rp_filter = 1
net.ipv4.conf.all.log_martians = 1
net.ipv4.conf.default.log_martians = 1

net.ipv4.conf.all.send_redirects = 0
net.ipv4.conf.default.send_redirects = 0

net.ipv4.conf.all.accept_redirects = 0
net.ipv4.conf.default.accept_redirects = 0

net.ipv4.conf.all.accept_source_route = 0
net.ipv4.conf.default.accept_source_route = 0

net.ipv6.conf.all.accept_redirects = 0
net.ipv6.conf.default.accept_redirects = 0

net.ipv6.conf.all.accept_source_route = 0
net.ipv6.conf.default.accept_source_route = 0

fs.protected_fifos = 2
fs.protected_regular = 2
fs.protected_symlinks = 1
fs.protected_hardlinks = 1
fs.suid_dumpable = 0
EOF
)"$'\n'

###############################################
# Disable legacy network protocols + firewire
###############################################
write_if_changed /etc/modprobe.d/disable-protocols.conf "$(cat << 'EOF'
install dccp /bin/false
install sctp /bin/false
install rds /bin/false
install tipc /bin/false

blacklist dccp
blacklist sctp
blacklist rds
blacklist tipc
EOF
)"$'\n'

write_if_changed /etc/modprobe.d/disable-firewire.conf "$(cat << 'EOF'
install firewire-ohci /bin/false
install firewire-sbp2 /bin/false

blacklist firewire-ohci
blacklist firewire-sbp2
EOF
)"$'\n'

# Optional: disable USB mass storage
if [ "$WITH_USB" = "1" ]; then
  write_if_changed /etc/modprobe.d/disable-usb-storage.conf "$(cat << 'EOF'
install usb-storage /bin/false
blacklist usb-storage
EOF
)"$'\n'
fi

###############################################
# Sudoers hardening
###############################################
if [ -d /etc/sudoers.d ]; then
  chmod 750 /etc/sudoers.d
  chown root:root /etc/sudoers.d
  find /etc/sudoers.d -type f -exec chown root:root {} \;
  find /etc/sudoers.d -type f -exec chmod 440 {} \;
fi

###############################################
# Restrict Core Dumps (limits + systemd-coredump)
###############################################
write_if_changed /etc/security/limits.d/99-hardening.conf "$(cat << 'EOF'
* hard core 0
EOF
)"$'\n'

write_if_changed /etc/systemd/coredump.conf.d/99-hardening.conf "$(cat << 'EOF'
[Coredump]
Storage=none
ProcessSizeMax=0
EOF
)"$'\n'

###############################################
# Restrictive default umask (AUTH-9328)
###############################################
if ! grep -qE '^UMASK[[:space:]]+027$' /etc/login.defs; then
  if grep -q '^UMASK' /etc/login.defs; then
    sed -i 's/^UMASK.*/UMASK           027/' /etc/login.defs
  else
    echo 'UMASK           027' >> /etc/login.defs
  fi
fi

###############################################
# File permissions (FILE-7524)
# Only for files/directories that actually exist.
# /boot/grub/grub.cfg is intentionally skipped: /boot is a vfat
# partition mounted with fmask=0077, so chmod fails there and
# the files are already readable by root only.
###############################################
for f in /etc/crontab /etc/cron.deny; do
  [ -f "$f" ] && chmod 600 "$f"
done

for d in /etc/cron.d /etc/cron.daily /etc/cron.hourly /etc/cron.weekly /etc/cron.monthly; do
  [ -d "$d" ] && chmod 700 "$d"
done

###############################################
# Vulnerable package audit (optional)
###############################################
if [ "$WITH_PKGS" = "1" ]; then
  pacman -S --needed --noconfirm arch-audit
fi

###############################################
# Disable SSH
###############################################
if systemctl list-unit-files sshd.service --no-legend 2>/dev/null | grep -q '^sshd.service'; then
  systemctl disable --now sshd.service
fi

###############################################
# Apply settings
###############################################
sysctl --system || echo "Warning: some sysctl keys could not be applied"

echo
echo "Hardening completed."
echo "Module (modprobe), limits and umask changes take effect after the next reboot/login."