#!/usr/bin/env bash
###############################################
# questions.sh
#
# Generic interactive prompts shared by every distro installer
# (fedora.sh, debian.sh, ubuntu.sh, ...).
#
# Usage (from a distro script, AFTER SCRIPT_DIR is defined):
#
#   source "$SCRIPT_DIR/questions.sh"
#   run_installer_questions
#
# IMPORTANT: this file must be `source`d, never executed with
# `bash questions.sh`, otherwise the variables it sets will not
# survive in the calling script.
###############################################

###############################################
# Desktop environment
###############################################

ask_desktop() {
    while :; do
        echo "Which desktop environment would you like to install?"
        echo "0) None"
        echo "1) KDE"
        echo "2) GNOME"
        echo
        echo "Please enter 0 for none, 1 for KDE, or 2 for GNOME."
        echo
        read -rp "Selection: " DESKTOP_CHOICE

        [[ "$DESKTOP_CHOICE" =~ ^[012]$ ]] && break
    done
    echo
}

###############################################
# Main browsers
###############################################

parse_browser_selection() {
    local browser
    local -a selected=()

    BROWSERS=()
    IFS=',' read -ra selected <<< "${1:-}"

    for browser in "${selected[@]}"; do
        browser="${browser//[[:space:]]/}"
        [[ "$browser" =~ ^[123]$ ]] || {
            BROWSERS=()
            return 1
        }
        BROWSERS+=("$browser")
    done

    ((${#BROWSERS[@]} > 0))
}

ask_browsers() {
    while :; do
        echo "Which main browser would you like to install?"
        echo "1) Brave"
        echo "2) Chrome"
        echo "3) Firefox"
        echo
        echo "Please select one or more browsers using comma-separated values (e.g. 1,3)."
        echo
        read -rp "Selection: " BROWSER_SELECTION

        parse_browser_selection "$BROWSER_SELECTION" && break
    done
    echo
}

###############################################
# Office suite
###############################################

ask_office() {
    while :; do
        echo "Which office suite would you like to install?"
        echo "1) ONLYOFFICE"
        echo "2) Nextcloud Office"
        echo "3) None"
        echo
        echo "Please enter 1 for ONLYOFFICE, 2 for Nextcloud Office, or 3 for none."
        echo
        read -rp "Selection: " INSTALL_OFFICE
        INSTALL_OFFICE="${INSTALL_OFFICE:-2}"
        [[ "$INSTALL_OFFICE" =~ ^[123]$ ]] && break
    done
    echo
}

###############################################
# Visual Studio Code
###############################################

ask_vscode() {
    while :; do
        read -rp "Do you want to install Visual Studio Code? (Y/n): " INSTALL_VSCODE
        INSTALL_VSCODE="${INSTALL_VSCODE:-Y}"
        [[ "$INSTALL_VSCODE" =~ ^([Yy]|[Nn])$ ]] && break
        echo "Please answer y or n."
    done
    echo
}

###############################################
# Distrobox
###############################################

ask_distrobox() {
    while :; do
        read -rp "Do you want to install and configure Distrobox? (Y/n): " DISTROBOX
        DISTROBOX="${DISTROBOX:-Y}"
        [[ "$DISTROBOX" =~ ^([Yy]|[Nn])$ ]] && break
        echo "Please answer y or n."
    done

    DISTROBOX="${DISTROBOX,,}"
    echo
}

###############################################
# Fastgate SMB share
###############################################

ask_fastgate_credentials() {
    local existing_git_email

    CRED_FILE="/etc/samba/fastgate.creds"
    install -d -m 700 /etc/samba
    CRED_STATE="missing"

    if [ -f "$CRED_FILE" ]; then
        if grep -qE "^username=.+" "$CRED_FILE" &&
           grep -qE "^password=.+" "$CRED_FILE"; then
            CRED_STATE="valid"
        else
            CRED_STATE="invalid"
        fi
    fi

    if [ "$CRED_STATE" = "valid" ]; then
        echo
        while :; do
            read -rp "Fastgate credentials already exist. Update credentials? (y/N): " CONFIRM
            CONFIRM="${CONFIRM:-N}"
            [[ "$CONFIRM" =~ ^([Yy]|[Nn])$ ]] && break
            echo "Please answer y or n."
        done

        if [[ "$CONFIRM" =~ ^[Yy]$ ]]; then
            CRED_STATE="update"
        fi
    fi

    if [ "$CRED_STATE" = "missing" ] ||
       [ "$CRED_STATE" = "invalid" ] ||
       [ "$CRED_STATE" = "update" ]; then

        echo
        echo "=== Fastgate credentials ==="

        while :; do
            read -rp "Username: " NAS_USER
            [ -n "$NAS_USER" ] && break
            echo "Username cannot be empty."
        done

        while :; do
            read -rsp "Password: " NAS_PASS
            echo
            [ -n "$NAS_PASS" ] && break
            echo "Password cannot be empty."
        done

        OLD_UMASK="$(umask)"
        umask 077

        cat > "$CRED_FILE" <<EOF
username=$NAS_USER
password=$NAS_PASS
EOF

        umask "$OLD_UMASK"
        chown root:root "$CRED_FILE"
        chmod 600 "$CRED_FILE"

        if ! grep -qE "^username=.+" "$CRED_FILE" ||
           ! grep -qE "^password=.+" "$CRED_FILE"; then
            echo "ERROR: failed to write valid Fastgate credentials to $CRED_FILE" >&2
            exit 1
        fi
    fi

    existing_git_email="${GIT_USER_EMAIL:-}"
    if [[ -z "$existing_git_email" ]]; then
        existing_git_email="$(
            runuser -u "$TARGET_USER" -- env HOME="$TARGET_HOME" \
                git config --global --get user.email 2>/dev/null || true
        )"
    fi
    if [[ "$existing_git_email" =~ ^[^[:space:]@]+@[^[:space:]@]+$ ]]; then
        GIT_USER_EMAIL="$existing_git_email"
    else
        while :; do
            read -rp "Git commit email (used for global Git configuration): " GIT_USER_EMAIL
            [[ "$GIT_USER_EMAIL" =~ ^[^[:space:]@]+@[^[:space:]@]+$ ]] && break
            echo "Please enter a valid email address."
        done
    fi
}

ask_fastgate() {
    while :; do
        read -rp "Do you want to mount the Fastgate SMB share? (Y/n): " RUN_FASTGATE
        RUN_FASTGATE="${RUN_FASTGATE:-Y}"
        [[ "$RUN_FASTGATE" =~ ^([Yy]|[Nn])$ ]] && break
        echo "Please answer y or n."
    done

    if [[ "$RUN_FASTGATE" =~ ^[Yy]$ ]]; then
        ask_fastgate_credentials
    fi

    echo
}

###############################################
# System hardening
###############################################

ask_hardening() {
    while :; do
        read -rp "Do you want to apply system hardening at the end of installation? (Y/n): " RUN_HARDENING
        RUN_HARDENING="${RUN_HARDENING:-Y}"
        [[ "$RUN_HARDENING" =~ ^([Yy]|[Nn])$ ]] && break
        echo "Please answer y or n."
    done
}

###############################################
# Hostname
###############################################

ask_hostname() {
    echo
    read -rp "Enter the hostname for this system: " NEW_HOSTNAME
    echo
}

###############################################
# Orchestrator: Arch
#
# Fully interactive. Exports everything for the child scripts.
###############################################

run_questions_arch() {
    # Desktop
    ask_desktop

    # Browsers
    ask_browsers

    # Flatpak (never asked, always yes)
    INSTALL_FLATPAK="y"

    # Office suite
    ask_office

    # Distrobox
    ask_distrobox

    # Vscode (not offered on Arch, so it must be set here)
    INSTALL_VSCODE="n"

    # Fastgate
    ask_fastgate

    # Hardening
    ask_hardening

    # Arch exports everything for the child scripts
    export DESKTOP_CHOICE BROWSERS INSTALL_FLATPAK INSTALL_OFFICE DISTROBOX
    export INSTALL_VSCODE RUN_FASTGATE RUN_HARDENING GIT_USER_EMAIL
}

###############################################
# Orchestrator: Fedora
#
# Fully interactive. Asks for the hostname first.
###############################################

run_questions_fedora() {
    # Hostname (Fedora only)
    ask_hostname

    # Desktop
    ask_desktop

    # Browsers
    ask_browsers

    # Flatpak (never asked, always yes)
    INSTALL_FLATPAK="y"

    # Office suite
    ask_office

    # Distrobox
    ask_distrobox

    # Visual Studio Code (skipped when Distrobox is used)
    if [[ "$DISTROBOX" == "y" ]]; then
        INSTALL_VSCODE="N"
    else
        ask_vscode
    fi

    # Fastgate
    ask_fastgate

    # Hardening
    ask_hardening
}

###############################################
# Orchestrator: Debian
#
# Fully interactive. No Distrobox.
###############################################

run_questions_debian() {
    # Desktop
    ask_desktop

    # Browsers
    ask_browsers

    # Flatpak (never asked, always yes)
    INSTALL_FLATPAK="y"

    # Office suite
    ask_office

    # Distrobox (not offered on Debian, so it must be set here)
    DISTROBOX="n"

    # Visual Studio Code
    ask_vscode

    # Fastgate
    ask_fastgate

    # Hardening
    ask_hardening
}

###############################################
# Orchestrator: Ubuntu
#
# Uses Snap instead of Flatpak, fixed browsers, no Distrobox.
###############################################

run_questions_ubuntu() {
    # Desktop: GNOME is already there if ubuntu-desktop-minimal is installed
    if dpkg-query -W -f='${db:Status-Status}' ubuntu-desktop-minimal 2>/dev/null |
           grep -qx "installed"; then
        DESKTOP_CHOICE="2"
        echo "Ubuntu GNOME is already installed; skipping desktop selection."
    else
        ask_desktop
    fi

    # Browsers (fixed: Brave + Firefox)
    BROWSERS=("1" "3")

    # Flatpak (disabled, Snap is used instead)
    INSTALL_FLATPAK="n"

    # Office suite
    ask_office

    # Distrobox (not offered on Ubuntu, so it must be set here)
    DISTROBOX="n"

    # Visual Studio Code
    ask_vscode

    # Fastgate
    ask_fastgate

    # Hardening
    ask_hardening
}

###############################################
# Orchestrator: dispatcher
###############################################

run_installer_questions() {
    # Common defaults, reset so nothing is inherited from the environment
    NEW_HOSTNAME=""
    GIT_USER_EMAIL=""

    case "${DISTRO:-}" in
        arch)   run_questions_arch ;;
        fedora) run_questions_fedora ;;
        debian) run_questions_debian ;;
        ubuntu) run_questions_ubuntu ;;
        *)
            echo "ERROR: Unsupported distro: ${DISTRO:-<unset>}" >&2
            exit 1
            ;;
    esac
}