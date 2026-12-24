#!/usr/bin/env bash
set -euo pipefail

export DEBIAN_FRONTEND=noninteractive

###############################################
# Arguments and environment validation
###############################################
TARGET_USER="${1:?Missing TARGET_USER (first argument)}"
INSTALL_OFFICE="${2:-3}"
DESKTOP_CHOICE="${DESKTOP_CHOICE:-0}"

case "$DESKTOP_CHOICE" in
    1)
        DESKTOP_ENV="kde"
        ;;
    2)
        DESKTOP_ENV="gnome"
        ;;
    0)
        DESKTOP_ENV="none"
        ;;
    *)
        echo "ERROR: Unsupported desktop choice: $DESKTOP_CHOICE" >&2
        exit 1
        ;;
esac

if [[ "$EUID" -ne 0 ]]; then
    echo "ERROR: This script must be run as root (sudo)." >&2
    exit 1
fi

TARGET_HOME="$(getent passwd "$TARGET_USER" | cut -d: -f6)"

if [[ -z "$TARGET_HOME" ]]; then
    echo "ERROR: User $TARGET_USER not found." >&2
    exit 1
fi

###############################################
# Execute commands as the target user
###############################################
run_as_user() {
    runuser -u "$TARGET_USER" -- \
        env \
        HOME="$TARGET_HOME" \
        XDG_CONFIG_HOME="$TARGET_HOME/.config" \
        XDG_DATA_HOME="$TARGET_HOME/.local/share" \
        "$@"
}

###############################################
# Detect native package manager
###############################################
if command -v apt-get >/dev/null 2>&1; then
    PACKAGE_MANAGER="apt"
elif command -v dnf >/dev/null 2>&1; then
    PACKAGE_MANAGER="dnf"
elif command -v pacman >/dev/null 2>&1; then
    PACKAGE_MANAGER="pacman"
else
    echo "ERROR: No supported package manager found." >&2
    exit 1
fi

###############################################
# Native Flatpak integration packages
###############################################
case "$PACKAGE_MANAGER:$DESKTOP_ENV" in
    apt:none)
        NATIVE_PACKAGES=(flatpak)
        ;;

    apt:kde)
        NATIVE_PACKAGES=(
            flatpak
            plasma-discover-backend-flatpak
            xdg-desktop-portal-kde
            kde-config-flatpak
        )
        ;;

    apt:gnome)
        NATIVE_PACKAGES=(
            flatpak
            xdg-desktop-portal-gnome
            gnome-software-plugin-flatpak
        )
        ;;

    dnf:none)
        NATIVE_PACKAGES=(flatpak)
        ;;

    dnf:kde)
        NATIVE_PACKAGES=(
            flatpak
            plasma-discover-flatpak
            xdg-desktop-portal-kde
        )
        ;;

    pacman:none)
        NATIVE_PACKAGES=(flatpak)
        ;;

    pacman:kde)
        NATIVE_PACKAGES=(
            flatpak
            xdg-desktop-portal-kde
        )
        ;;

    pacman:gnome)
        NATIVE_PACKAGES=(flatpak)
        echo "Arch GNOME is unavailable; installing Flatpak without GNOME integration."
        ;;

    dnf:gnome)
        NATIVE_PACKAGES=(
            flatpak
            gnome-software
            xdg-desktop-portal-gnome
        )
        ;;
esac

###############################################
# Install native integration packages
###############################################
case "$PACKAGE_MANAGER" in
    apt)
        apt-get install -y "${NATIVE_PACKAGES[@]}"
        ;;

    dnf)
        dnf install -y "${NATIVE_PACKAGES[@]}"
        ;;

    pacman)
        pacman -S --needed --noconfirm "${NATIVE_PACKAGES[@]}"
        ;;
esac

###############################################
# Configure Flathub system-wide
###############################################
flatpak remote-add \
    --if-not-exists \
    --system \
    flathub \
    https://dl.flathub.org/repo/flathub.flatpakrepo

###############################################
# Flatpak application definitions
###############################################
BROWSER_APP="io.gitlab.librewolf-community"

if [[ "$DESKTOP_ENV" == "kde" ]]; then
    Torrent_App="com.transmissionbt.Transmission-qt"
else
    Torrent_App="com.transmissionbt.Transmission"
fi

case "$DESKTOP_ENV" in
    none)
        FLATPAK_APPS=("$BROWSER_APP" "$Torrent_App")
        ;;

    kde)
        FLATPAK_APPS=(
            org.gtk.Gtk3theme.Breeze
            "$BROWSER_APP"
            "$Torrent_App"
        )
        ;;

    gnome)
        FLATPAK_APPS=(
            com.github.tchx84.Flatseal
            com.github.PintaProject.Pinta
            "$BROWSER_APP"
            "$Torrent_App"
        )
        ;;
esac

if [[ "$INSTALL_OFFICE" == "1" ]]; then
    FLATPAK_APPS+=("org.onlyoffice.desktopeditors")
fi

###############################################
# Install Flatpak applications
###############################################
flatpak install \
    -y \
    --noninteractive \
    --system \
    flathub \
    "${FLATPAK_APPS[@]}"

###############################################
# ONLYOFFICE desktop theme
###############################################
if [[ "$INSTALL_OFFICE" == "1" ]]; then
    run_as_user flatpak override \
        --user \
        --env=GTK_THEME=Adwaita:dark \
        org.onlyoffice.desktopeditors
fi

###############################################
# Browser security overrides
###############################################
run_as_user flatpak override \
    --user \
    "$BROWSER_APP" \
    --nofilesystem=host \
    --nodevice=all \
    --nosocket=x11 \
    --nosocket=pcsc \
    --nosocket=cups \
    --nosocket=fallback-x11 \
    --unshare=ipc \
    --nofilesystem=xdg-download \
    --no-talk-name=org.freedesktop.FileManager1 \
    --no-talk-name='org.gtk.vfs.*' \
    --talk-name=org.freedesktop.portal.Desktop \
    --talk-name=org.freedesktop.ScreenSaver

###############################################
# Torrent app security overrides
###############################################
case "$DESKTOP_ENV" in
    none|kde|gnome)
        run_as_user flatpak override \
            --user \
            "$Torrent_App" \
            --nofilesystem=host \
            --nodevice=all \
            --nosocket=x11 \
            --nosocket=fallback-x11 \
            --nosocket=pcsc \
            --nosocket=cups \
            --unshare=ipc \
            --no-talk-name='org.gtk.vfs.*' \
            --talk-name=org.freedesktop.ScreenSaver
        ;;
esac

###############################################
# Finished
###############################################
echo
echo "Flatpak configuration completed."
echo "Package manager: $PACKAGE_MANAGER"
echo "Desktop environment: $DESKTOP_ENV"
