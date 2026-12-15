#!/usr/bin/env bash
set -euo pipefail

###############################################
# Root check
###############################################
if [ "$EUID" -ne 0 ]; then
  echo "Run as root (sudo)"
  exit 1
fi

###############################################
# Disable SSH
###############################################
if systemctl list-unit-files sshd.service --no-legend 2>/dev/null | grep -q '^sshd.service'; then
	systemctl disable --now sshd.service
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

  printf "%s" "$content" > "$file"
}

###############################################
# Kernel Hardening
###############################################
write_if_changed /etc/sysctl.d/99-hardening.conf "$(cat << 'EOF'
kernel.randomize_va_space = 2
net.ipv4.tcp_syncookies = 1
fs.protected_hardlinks = 1
fs.protected_symlinks = 1
kernel.kptr_restrict=2
kernel.yama.ptrace_scope=1
fs.protected_fifos=2
fs.protected_regular=2
kernel.unprivileged_bpf_disabled=1
kernel.sysrq = 0
fs.suid_dumpable = 0
EOF
)"

###############################################
# Disable legacy network protocols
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
)"

################################################
# Restrict Core Dumps
###############################################
write_if_changed /etc/security/limits.d/99-hardening.conf "$(cat << 'EOF'
* hard core 0
EOF
)"

###############################################
# Apply settings
###############################################
sysctl --system

echo
echo "Hardening completed."