#!/usr/bin/env bash
set -euo pipefail
umask 022

export DEBIAN_FRONTEND=noninteractive
export DEBIAN_PRIORITY=critical
export APT_LISTCHANGES_FRONTEND=none
export NEEDRESTART_SUSPEND=1

###############################################
# Root check
###############################################
if [ "$EUID" -ne 0 ]; then
    echo "Run as root (sudo)"
    exit 1
fi

###############################################
# APT preparation
###############################################
# Stop automatic package activity
systemctl stop apt-daily.timer apt-daily-upgrade.timer 2>/dev/null || true
systemctl stop apt-daily.service apt-daily-upgrade.service 2>/dev/null || true

# Wait for any existing package operation to finish
while fuser /var/lib/dpkg/lock-frontend \
            /var/lib/dpkg/lock \
            /var/cache/apt/archives/lock \
            /var/cache/debconf/config.dat >/dev/null 2>&1; do
    echo "Waiting for another package process to finish..."
    sleep 2
done

###############################################
# Variables
###############################################
TARGET_USER="${SUDO_USER:-${USER:-root}}"
TARGET_HOME=$(getent passwd "$TARGET_USER" | cut -d: -f6)
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
GIT_DIR="$(dirname "$SCRIPT_DIR")"
DISTRO="ubuntu"
export DISTRO

###############################################
# Functions
###############################################
WRITE_CHANGED=0

write_if_changed() {
    local file="$1"
    local content="$2"

    WRITE_CHANGED=0

    if [ -f "$file" ] && printf "%s" "$content" | cmp -s - "$file"; then
        return 0
    fi

    printf "%s" "$content" > "$file"
    WRITE_CHANGED=1
}

apt_install() {
    apt-get install -y \
        -o DPkg::Lock::Timeout=300 \
        -o Dpkg::Options::="--force-confdef" \
        -o Dpkg::Options::="--force-confold" \
        "$@"
}

###############################################
# Full Verbose Logging
###############################################
LOG_FILE="$TARGET_HOME/install.log"

runuser -u "$TARGET_USER" -- touch "$LOG_FILE"

exec > >(runuser -u "$TARGET_USER" -- tee -a "$LOG_FILE") 2>&1

###############################################
# System update command
###############################################
bash "$GIT_DIR/update.sh"

###############################################
# Questions
###############################################
source "$GIT_DIR/questions.sh"
run_installer_questions
export DESKTOP_CHOICE

###############################################
# Base dependencies
###############################################
apt-get update
apt_install gpg curl debconf-utils

install -d -m 0755 /etc/apt/keyrings

###############################################
# Microsoft Core Fonts EULA
###############################################
echo "ttf-mscorefonts-installer msttcorefonts/accepted-mscorefonts-eula select true" \
    | debconf-set-selections

###############################################
# Intel media driver
###############################################
if grep -qs 0x8086 /sys/class/drm/card*/device/vendor; then
    apt_install intel-media-va-driver-non-free
fi

###############################################
# Desktop Environment
###############################################
case "$DESKTOP_CHOICE" in
    1)
        echo
        echo "Installing KDE Plasma..."
        bash "$SCRIPT_DIR/kde.sh" "$TARGET_USER" "$INSTALL_FLATPAK" "$INSTALL_OFFICE"
        ;;

    2)
        echo
        echo "Installing GNOME..."
        bash "$SCRIPT_DIR/gnome.sh" "$TARGET_USER" "$INSTALL_FLATPAK" "$INSTALL_OFFICE"
        ;;
esac

###############################################
# Browsers
###############################################
for browser in "${BROWSERS[@]}"; do
    browser="${browser// /}"

    case "$browser" in
        1)
            bash "$SCRIPT_DIR/brave.sh"
            ;;
        2)
            bash "$SCRIPT_DIR/chrome.sh"
            ;;
        3)
            bash "$SCRIPT_DIR/firefox.sh"
            ;;
    esac
done

###############################################
# Packages from the Ubuntu archive
###############################################
PKGS=(
    # Fonts & icons
    fonts-crosextra-carlito
    fonts-crosextra-caladea
    fonts-firacode
    fonts-noto-core
    fonts-noto-cjk
    fonts-noto-color-emoji
    papirus-icon-theme

    # Multimedia
    ffmpeg
    ffmpegthumbnailer
    lsp-plugins-lv2

    # Common utilities
    fastfetch
    unrar
    debsums
    starship
    nvme-cli
    rclone
    inotify-tools
    util-linux
    wakeonlan
    udisks2
    upower
    ddcutil
    ethtool
    mtr-tiny
    tcpdump

    # Printing & scanning
    cups
    printer-driver-gutenprint
    printer-driver-cups-pdf
    sane
    sane-airscan

    # Firewall
    ufw
)

if [[ "$RUN_FASTGATE" =~ ^[Yy]$ ]]; then
    PKGS+=(cifs-utils)
fi

apt_install "${PKGS[@]}"

###############################################
# Ubuntu Restricted Extras
###############################################
RESTRICTED_ATTEMPTS=3
RESTRICTED_DELAY=10

for ((attempt=1; attempt<=RESTRICTED_ATTEMPTS; attempt++)); do
    echo
    echo "Installing ubuntu-restricted-extras (attempt $attempt/$RESTRICTED_ATTEMPTS)..."

    if apt_install ubuntu-restricted-extras; then
        echo "ubuntu-restricted-extras installation completed."
        break
    fi

    if (( attempt == RESTRICTED_ATTEMPTS )); then
        echo "ERROR: ubuntu-restricted-extras failed after $RESTRICTED_ATTEMPTS attempts. See $LOG_FILE." >&2
        exit 1
    fi

    echo "Waiting ${RESTRICTED_DELAY}s before recovering and retrying..."
    sleep "$RESTRICTED_DELAY"

    if ! dpkg --force-confdef --force-confold --configure -a; then
        echo "WARNING: Pending package configuration failed; trying APT repair." >&2
        apt_install --fix-broken || \
            echo "WARNING: APT repair failed; retrying the package install." >&2
    fi
done

###############################################
# Office
###############################################
case "$INSTALL_OFFICE" in
    1)
        echo "ONLYOFFICE installation delegated to the desktop setup."
        ;;
    2)
        bash "$SCRIPT_DIR/nextcloud.sh"
        ;;
    3)
        echo "Skipping office suite installation."
        ;;
    *)
        echo "ERROR: Unsupported office suite choice: $INSTALL_OFFICE" >&2
        exit 1
        ;;
esac

###############################################
# Visual Studio Code
###############################################
if [[ "$INSTALL_VSCODE" =~ ^[Yy]$ ]]; then
    bash "$SCRIPT_DIR/vscode.sh"
fi

###############################################
# Distrobox
###############################################
if [[ "$DISTROBOX" == "yes" ]]; then
    apt_install distrobox
    usermod --add-subuids 100000-165535 --add-subgids 100000-165535 "$TARGET_USER"
fi

###############################################
# Printing configuration
###############################################
usermod -aG lpadmin "$TARGET_USER"
systemctl enable cups

if [ -n "$(systemctl list-unit-files --no-legend cups-browsed.service)" ]; then
    systemctl disable cups-browsed.service
fi

AIRSCAN_CONF="/etc/sane.d/airscan.conf"

if ! grep -qE '^[[:space:]]*scanner[[:space:]]*=' "$AIRSCAN_CONF"; then
    sed -i \
        '/^\[devices\]$/a scanner = http://192.168.1.10/eSCL' \
        "$AIRSCAN_CONF"
fi

###############################################
# Firewall
###############################################
ufw default deny incoming
ufw default allow outgoing
ufw --force enable

###############################################
# GRUB
###############################################
install -d -m 0755 /etc/default/grub.d

write_if_changed /etc/default/grub.d/99-custom.cfg "$(cat <<'EOF'
GRUB_TIMEOUT_STYLE=hidden
GRUB_TIMEOUT=3
GRUB_CMDLINE_LINUX_DEFAULT="quiet splash loglevel=3"
EOF
)"

if [ "$WRITE_CHANGED" -eq 1 ]; then
    update-grub
fi

###############################################
# Locale
###############################################
grep -qxF 'it_IT.UTF-8 UTF-8' /etc/locale.gen || \
    echo 'it_IT.UTF-8 UTF-8' >> /etc/locale.gen

if ! locale -a | grep -qi '^it_IT\.utf-\?8$'; then
    locale-gen
fi

###############################################
# Fastgate
###############################################
if [[ "$RUN_FASTGATE" =~ ^[Yy]$ ]]; then
    bash "$GIT_DIR/fastgate.sh"
fi

###############################################
# Hardening
###############################################
if [[ "$RUN_HARDENING" =~ ^[Yy]$ ]] && \
   [ -f "$SCRIPT_DIR/hard_ubu.sh" ]; then
    bash "$SCRIPT_DIR/hard_ubu.sh"
fi

################################################
# Lid switch
################################################
LOGIND_LID_CONF="/etc/systemd/logind.conf.d/no-lid-suspend.conf"

LOGIND_LID_CONTENT="$(cat <<'EOF'
[Login]
HandleLidSwitch=ignore
HandleLidSwitchExternalPower=ignore
EOF
)"

install -d -m 0755 "$(dirname "$LOGIND_LID_CONF")"
write_if_changed "$LOGIND_LID_CONF" "$LOGIND_LID_CONTENT"
chmod 0644 "$LOGIND_LID_CONF"

###############################################
# Network Manager only
###############################################
apt_install network-manager

NETPLAN_FILE="/etc/netplan/99-NetworkManager.yaml"

NETPLAN_CONTENT=$(cat <<'EOF'
network:
  version: 2
  renderer: NetworkManager
EOF
)

# Skipped when netplan is not installed
if command -v netplan >/dev/null 2>&1; then
    install -d -m 0755 "$(dirname "$NETPLAN_FILE")"
    write_if_changed "$NETPLAN_FILE" "$NETPLAN_CONTENT"
    chown root:root "$NETPLAN_FILE"
    chmod 600 "$NETPLAN_FILE"
    netplan generate
fi

systemctl enable NetworkManager

systemctl disable systemd-networkd.service 2>/dev/null || true
systemctl disable systemd-networkd.socket 2>/dev/null || true
systemctl disable systemd-networkd-wait-online.service 2>/dev/null || true

###############################################
# Cleanup
###############################################
apt-get -y autoremove
apt-get clean

###############################################
# User session script
###############################################
USER_SCRIPT="$GIT_DIR/user_customization.sh"

if [ -f "$USER_SCRIPT" ]; then
    echo "Running user session script: $USER_SCRIPT"

    runuser -u "$TARGET_USER" -- env \
        DESKTOP_CHOICE="$DESKTOP_CHOICE" \
        DISTRO="$DISTRO" \
        DISTROBOX="$DISTROBOX" \
        RUN_FASTGATE="$RUN_FASTGATE" \
        bash "$USER_SCRIPT"
fi

