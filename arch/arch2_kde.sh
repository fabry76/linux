#!/bin/bash
# Arch post-install: minimal KDE Plasma (Wayland) + Plasma Login Manager
# Run as root on the installed system, after first boot, with network up.
# Official repos only (no AUR).
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
GIT_DIR="$(dirname "$SCRIPT_DIR")"

USERNAME=fabri
PAC="pacman -S --needed --noconfirm"


###############################################
# System update command
###############################################
bash "$GIT_DIR/update.sh"

### SYSTEM UPDATE
pacman -Syu --noconfirm


### KDE PLASMA (full, via plasma-meta)
# No --noconfirm here: pacman may ask which provider to use (phonon/qt6-multimedia backends)
# plasma-meta already pulls plasma-desktop, plasma-login-manager (no SDDM), plasma-nm, plasma-pa,
# bluedevil, kscreen, kinfocenter, plasma-systemmonitor, plasma-firewall, kde-gtk-config, breeze-gtk,
# xdg-desktop-portal-kde, kwallet-pam, print-manager, spectacle, flatpak-kcm, discover, kdeplasma-addons...
# Do NOT use the "plasma" group: it includes sddm-kcm, which pulls in SDDM
pacman -S --needed plasma-meta

# Everything else (not part of plasma-meta)
pacman -S --needed \
  kwalletmanager power-profiles-daemon dmidecode geoclue2 udisks2 \
  pipewire-pulse pipewire-alsa wireplumber bluez bluez-utils \
  dolphin konsole kate ark okular gwenview kcalc kdialog kio-extras \
  kdegraphics-thumbnailers ffmpegthumbs partitionmanager isoimagewriter transmission-qt \
  kamoso kolourpaint ksystemlog kalk

### LOGIN MANAGER (Plasma Login Manager instead of SDDM)
systemctl enable --force plasmalogin.service
# System-wide keyboard layout (used by KWin; check the Login Screen module in System Settings too)
localectl set-x11-keymap it


### SERVICES
systemctl enable bluetooth.service
systemctl enable power-profiles-daemon.service


### APPLICATIONS
$PAC firefox vim htop fastfetch cronie podman distrobox starship mpv
# Rootless podman/distrobox
usermod --add-subuids 100000-165535 --add-subgids 100000-165535 "$USERNAME"


### UTILITIES
# bind provides dig/host/nslookup (dnsutils was merged into bind)
$PAC wget unrar unzip 7zip fuse2 ffmpeg gst-libav gst-plugins-ugly plocate appstream bind whois inetutils net-tools
systemctl enable plocate-updatedb.timer


### FONTS
# Single Nerd Font instead of the whole nerd-fonts group (very large)
$PAC ttf-ubuntu-font-family ttf-opensans ttf-carlito ttf-caladea ttf-liberation ttf-inconsolata ttf-dejavu noto-fonts noto-fonts-emoji adobe-source-code-pro-fonts adobe-source-sans-fonts adobe-source-serif-fonts ttf-jetbrains-mono-nerd


### NETWORK (mDNS)
$PAC nss-mdns avahi
systemctl enable avahi-daemon.service
grep -q mdns_minimal /etc/nsswitch.conf || sed -i 's/resolve/mdns_minimal [NOTFOUND=return] resolve/' /etc/nsswitch.conf


### FIREWALL
$PAC ufw
systemctl enable ufw.service
ufw default deny incoming
ufw default allow outgoing
# sshd stays enabled: without this rule SSH is blocked (limit = rate-limited allow)
ufw limit ssh
ufw --force enable


### FLATPAK
$PAC flatpak
flatpak remote-add --if-not-exists flathub https://dl.flathub.org/repo/flathub.flatpakrepo
flatpak install --system -y flathub org.onlyoffice.desktopeditors


### PRINTING AND SCANNING
# Driverless/IPP does not work on this printer: hplip provides HP PCL drivers/PPDs
# Check available drivers after install with: lpinfo -m | grep -i pcl
$PAC cups cups-pdf hplip sane sane-airscan skanpage
systemctl enable cups.service
sed -i 's+#Out /var/spool/cups-pdf/${USER}+Out /home/${USER}/Documents+' /etc/cups/cups-pdf.conf


### FASTGATE (SMB client only, no samba server)
$PAC cifs-utils smbclient


### SLEEP
# s2idle instead of S3 deep sleep
mkdir -p /etc/systemd/sleep.conf.d
tee /etc/systemd/sleep.conf.d/freeze.conf << END
[Sleep]
SuspendState=freeze
END


echo "Done. Reboot to start Plasma Login Manager."