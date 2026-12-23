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
DISTRO="debian"
DEBIAN_RELEASE="testing"
export DISTRO DEBIAN_RELEASE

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
# Sudo command path
###############################################
SUDOERS_DROPIN="/etc/sudoers.d/99-local-path"
SUDOERS_CONTENT='Defaults secure_path="/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin"'

install -d -m 0750 /etc/sudoers.d
write_if_changed "$SUDOERS_DROPIN" "$SUDOERS_CONTENT"
chown root:root "$SUDOERS_DROPIN"
chmod 0440 "$SUDOERS_DROPIN"
visudo -c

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
apt-get update
apt-get upgrade -y

###############################################
# Questions
###############################################
source "$GIT_DIR/questions.sh"
run_installer_questions
export DESKTOP_CHOICE

###############################################
# Dependencies for key management & repositories
###############################################
apt_install gpg curl debconf-utils
install -d -m 0755 /etc/apt/keyrings

###############################################
# Debian Repositories
###############################################
# Disable legacy sources.list
if [ -f /etc/apt/sources.list ]; then
  if [ ! -f /etc/apt/sources.list.bak ]; then
    mv /etc/apt/sources.list /etc/apt/sources.list.bak
  fi
fi

# Create new debian.sources (Debian testing, rolling)
# non-free-firmware is required for the firmware packages below
DEBIAN_SOURCES="/etc/apt/sources.list.d/debian.sources"

write_if_changed "$DEBIAN_SOURCES" "$(cat << 'EOF'
Types: deb deb-src
URIs: https://deb.debian.org/debian/
Suites: testing
Components: main contrib non-free non-free-firmware
Signed-By: /usr/share/keyrings/debian-archive-keyring.gpg
EOF
)"

###############################################
# Update Repositories
###############################################
apt-get update
apt-get -y full-upgrade

###############################################
# Initial Firmware, Drivers and Utilities
###############################################
FIRMWARE_PKGS=(
    firmware-linux
    firmware-linux-nonfree
    firmware-misc-nonfree
    firmware-sof-signed
    firmware-realtek
    firmware-iwlwifi
)

FW_AVAILABLE=()
FW_MISSING=()

for pkg in "${FIRMWARE_PKGS[@]}"; do
    if apt-cache show "$pkg" >/dev/null 2>&1; then
        FW_AVAILABLE+=("$pkg")
    else
        FW_MISSING+=("$pkg")
    fi
done

if [ "${#FW_AVAILABLE[@]}" -gt 0 ]; then
    apt_install "${FW_AVAILABLE[@]}"
fi

if [ "${#FW_MISSING[@]}" -gt 0 ]; then
    echo "WARNING: firmware packages not found in the testing repositories: ${FW_MISSING[*]}" >&2
fi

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
        bash "$SCRIPT_DIR/kde.sh" "$TARGET_USER"
        ;;
    2)
        echo
        echo "Installing GNOME..."
        bash "$SCRIPT_DIR/gnome.sh" "$TARGET_USER"
        ;;
esac

###############################################
# Browsers
###############################################
for browser in "${BROWSERS[@]}"; do
    browser="${browser// /}"

    case "$browser" in
        1)
            bash "$GIT_DIR/brave.sh"
            ;;
        2)
            bash "$GIT_DIR/chrome.sh"
            ;;
        3)
            bash "$GIT_DIR/firefox.sh"
            ;;
    esac
done

###############################################
# Office
###############################################
if [[ "$INSTALL_FLATPAK" =~ ^[Yy]$ ]] || [[ "$INSTALL_OFFICE" == "1" ]]; then
    bash "$GIT_DIR/flatpak.sh" "$TARGET_USER" "$INSTALL_OFFICE"
fi

case "$INSTALL_OFFICE" in
    1)
        echo "ONLYOFFICE installation delegated to the desktop setup."
        ;;
    2)
    bash "$GIT_DIR/nextcloud.sh"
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
    bash "$GIT_DIR/vscode.sh"
fi

###############################################
# Distrobox
###############################################
if [[ "$DISTROBOX" == "y" ]]; then
  apt_install distrobox
  usermod --add-subuids 100000-165535 --add-subgids 100000-165535 "$TARGET_USER"
fi

##############################################
# Common Utilities and Configurations
###############################################
apt_install vim htop fastfetch unrar plymouth-themes fwupd debsums starship nvme-cli inotify-tools util-linux unattended-upgrades wakeonlan udisks2 upower ddcutil ethtool mtr-tiny tcpdump

if grep -qs GenuineIntel /proc/cpuinfo; then
    apt_install thermald
    systemctl enable thermald
fi

plymouth-set-default-theme spinner -R

###############################################
# Multimedia
###############################################
apt_install ffmpeg gstreamer1.0-libav gstreamer1.0-plugins-{bad,ugly} lsp-plugins-lv2

###############################################
# Fonts & Icons
###############################################
echo ttf-mscorefonts-installer msttcorefonts/accepted-mscorefonts-eula select true | debconf-set-selections
apt_install ttf-mscorefonts-installer fonts-ubuntu fonts-crosextra-carlito fonts-crosextra-caladea fonts-firacode fonts-noto
apt_install papirus-icon-theme

###############################################
# Printing & Scanning
###############################################
apt_install cups printer-driver-gutenprint printer-driver-cups-pdf sane-utils sane-airscan
systemctl enable cups
usermod -aG lpadmin "$TARGET_USER"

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
# Network Manager only
###############################################
apt_install network-manager

INTERFACES_FILE="/etc/network/interfaces"

INTERFACES_CONTENT=$(cat << 'EOF'
auto lo
iface lo inet loopback
EOF
)

write_if_changed "$INTERFACES_FILE" "$INTERFACES_CONTENT"

systemctl enable NetworkManager
systemctl restart NetworkManager

###############################################
# Firewall
###############################################
apt_install ufw

ufw default deny incoming
ufw default allow outgoing
ufw --force enable

###############################################
# GRUB
###############################################
install -d -m 0755 /etc/default/grub.d

write_if_changed /etc/default/grub.d/99-custom.cfg "$(cat <<'EOF'
GRUB_TIMEOUT_STYLE=menu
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

LOCALE_FILE="/etc/default/locale"
LOCALE_CONTENT="$(cat <<'EOF'
LANG="en_US.UTF-8"
LANGUAGE="en_US:en"
LC_CTYPE="en_US.UTF-8"
LC_NUMERIC="it_IT.UTF-8"
LC_TIME="it_IT.UTF-8"
LC_COLLATE="en_US.UTF-8"
LC_MONETARY="it_IT.UTF-8"
LC_MESSAGES="en_US.UTF-8"
LC_PAPER="it_IT.UTF-8"
LC_NAME="it_IT.UTF-8"
LC_ADDRESS="it_IT.UTF-8"
LC_TELEPHONE="it_IT.UTF-8"
LC_MEASUREMENT="it_IT.UTF-8"
EOF
)"

write_if_changed "$LOCALE_FILE" "$LOCALE_CONTENT"

###############################################
# Fastgate
###############################################
if [[ "$RUN_FASTGATE" =~ ^[Yy]$ ]]; then
    apt_install cifs-utils
    bash "$GIT_DIR/fastgate.sh"
fi

###############################################
# Hardening
###############################################
if [ -f "$SCRIPT_DIR/hard_deb.sh" ]; then
  if [[ "$RUN_HARDENING" =~ ^[Yy]$ ]]; then
    bash "$SCRIPT_DIR/hard_deb.sh"
  fi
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
# Cleanup
###############################################
apt-get -y autoremove
apt-get clean

echo "System installation completed."

###############################################
# User session script
###############################################
USER_SCRIPT="$GIT_DIR/user_customization.sh"

if [ -f "$USER_SCRIPT" ]; then
    echo "Running user session script: $USER_SCRIPT"

    runuser -u "$TARGET_USER" -- env \
        XDG_RUNTIME_DIR="/run/user/$(id -u "$TARGET_USER")" \
        DESKTOP_CHOICE="$DESKTOP_CHOICE" \
        DISTRO="$DISTRO" \
        DISTROBOX="$DISTROBOX" \
        INSTALL_FLATPAK="$INSTALL_FLATPAK" \
        RUN_FASTGATE="$RUN_FASTGATE" \
        GIT_USER_EMAIL="$GIT_USER_EMAIL" \
        bash "$USER_SCRIPT"
fi
