#!/usr/bin/env bash
set -euo pipefail

###############################################
# Arguments and environment validation
###############################################
TARGET_USER="${1:-fabri}"
INSTALL_FLATPAK="${2:-y}"
INSTALL_OFFICE="${3:-3}"

if [[ "$EUID" -ne 0 ]]; then
    echo "ERROR: This script must be run as root (sudo)." >&2
    exit 1
fi

TARGET_HOME="$(getent passwd "$TARGET_USER" | cut -d: -f6)"

if [[ -z "$TARGET_HOME" ]]; then
    echo "ERROR: User $TARGET_USER not found." >&2
    exit 1
fi

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
GIT_DIR="$(dirname "$SCRIPT_DIR")"

PACMAN=(pacman -S --needed --noconfirm)

###############################################
# System update
###############################################
bash "$GIT_DIR/update.sh"

###############################################
# KDE Plasma and applications
###############################################
"${PACMAN[@]}" plasma-meta

KDE_APPS=(
    konsole
    dolphin
    ark
    kwrite
    isoimagewriter
    kolourpaint
    gwenview
    okular
    kcolorchooser
    kcharselect
    krecorder
    skanpage
    kclock
    kamoso
    kalk
    filelight
    mpv
    transmission-qt
    partitionmanager
    kwalletmanager
    kdegraphics-thumbnailers
    kio-extras
)

"${PACMAN[@]}" "${KDE_APPS[@]}"

# System support for Plasma
KDE_SUPPORT=(
    power-profiles-daemon
    dmidecode
    geoclue
    udisks2
)

"${PACMAN[@]}" "${KDE_SUPPORT[@]}"

###############################################
# Login manager
###############################################
systemctl enable --force plasmalogin.service
systemctl set-default graphical.target

###############################################
# Desktop services
###############################################
DESKTOP_SERVICES=(
    bluez
    bluez-utils
    pipewire
    pipewire-alsa
    pipewire-pulse
    wireplumber
)

"${PACMAN[@]}" "${DESKTOP_SERVICES[@]}"
systemctl enable bluetooth.service
systemctl enable power-profiles-daemon.service

###############################################
# Browsers
###############################################
"${PACMAN[@]}" firefox

###############################################
# Applications and containers
###############################################
"${PACMAN[@]}" \
    vim \
    htop \
    fastfetch \
    cronie \
    podman \
    distrobox \
    starship

# Reserve subordinate IDs for rootless containers.
usermod --add-subuids 100000-165535 --add-subgids 100000-165535 "$TARGET_USER"

###############################################
# System utilities
###############################################
"${PACMAN[@]}" \
    wget \
    rclone \
    unrar \
    unzip \
    7zip \
    tar \
    zip \
    fuse2 \
    pciutils \
    bat \
    bind \
    lsof \
    ncdu \
    nmap \
    rsync \
    smartmontools \
    nvme-cli \
    traceroute \
    cabextract \
    inotify-tools \
    ddcutil \
    ethtool \
    mtr \
    tcpdump \
    whois \
    inetutils \
    net-tools \
    plocate \
    appstream

systemctl enable plocate-updatedb.timer

###############################################
# Multimedia
###############################################
"${PACMAN[@]}" \
    ffmpeg \
    gst-libav \
    gst-plugins-base \
    gst-plugins-good \
    gst-plugins-bad \
    gst-plugins-ugly \
    ffmpegthumbnailer \
    sof-firmware \
    lsp-plugins-lv2

if grep -qs 0x8086 /sys/class/drm/card*/device/vendor 2>/dev/null; then
    "${PACMAN[@]}" intel-media-driver
fi

###############################################
# Fonts
###############################################
"${PACMAN[@]}" \
    noto-fonts \
    noto-fonts-cjk \
    noto-fonts-emoji \
    ttf-ubuntu-font-family \
    ttf-opensans \
    ttf-carlito \
    ttf-caladea \
    ttf-liberation \
    ttf-inconsolata \
    ttf-dejavu \
    adobe-source-code-pro-fonts \
    adobe-source-sans-fonts \
    adobe-source-serif-fonts \
    ttf-jetbrains-mono-nerd

###############################################
# Networking and mDNS
###############################################
"${PACMAN[@]}" nss-mdns avahi
systemctl enable avahi-daemon.service
grep -q mdns_minimal /etc/nsswitch.conf ||
    sed -i 's/resolve/mdns_minimal [NOTFOUND=return] resolve/' /etc/nsswitch.conf

"${PACMAN[@]}" ufw
systemctl enable ufw.service
ufw default deny incoming
ufw default allow outgoing
ufw limit ssh
ufw --force enable

###############################################
# Printing and scanning
###############################################
"${PACMAN[@]}" \
    cups \
    cups-pdf \
    hplip \
    sane \
    sane-airscan

systemctl enable cups.service

if [[ -f /etc/cups/cups-pdf.conf ]]; then
    sed -i "s|^#\{0,1\}Out .*|Out $TARGET_HOME/Documents|" /etc/cups/cups-pdf.conf
fi

###############################################
# Fastgate SMB client
###############################################
"${PACMAN[@]}" cifs-utils smbclient

###############################################
# Flatpak
###############################################
if [[ "$INSTALL_FLATPAK" =~ ^[Yy]$ ]] || [[ "$INSTALL_OFFICE" == "1" ]]; then
    "${PACMAN[@]}" flatpak
    flatpak remote-add --if-not-exists --system flathub \
        https://dl.flathub.org/repo/flathub.flatpakrepo

    if [[ "$INSTALL_OFFICE" == "1" ]]; then
        flatpak install --system -y flathub org.onlyoffice.desktopeditors
    fi
fi

###############################################
# Firmware and CPU services
###############################################
if grep -qs GenuineIntel /proc/cpuinfo; then
    "${PACMAN[@]}" thermald
    systemctl enable thermald.service
fi

###############################################
# s2idle sleep configuration
###############################################
install -d -m 755 /etc/systemd/sleep.conf.d

cat > /etc/systemd/sleep.conf.d/freeze.conf <<'EOF'
[Sleep]
SuspendState=freeze
EOF

echo "Done. Reboot to start Plasma Login Manager."