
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
    if [[ "${DISTRO:-}" == "arch" ]]; then
        while :; do
            echo "Which desktop environment would you like to install?"
            echo "0) None"
            echo "1) KDE"
            echo
            echo "Please enter 0 for none or 1 for KDE."
            echo
            read -rp "Selection: " DESKTOP_CHOICE

            [[ "$DESKTOP_CHOICE" =~ ^[01]$ ]] && break
        done
    else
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
    fi
    echo
}

###############################################
# Main browsers
###############################################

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

        VALID=true
        IFS=',' read -ra BROWSERS <<< "$BROWSER_SELECTION"

        for browser in "${BROWSERS[@]}"; do
            browser="${browser// /}"
            [[ $browser =~ ^[123]$ ]] || {
                VALID=false
                break
            }
        done

        $VALID && break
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
# Orchestrator
###############################################

run_installer_questions() {

    # Initialize distro-specific variables
    NEW_HOSTNAME=""
    DISTROBOX="n"
    GIT_USER_EMAIL=""

    # Hostname: Fedora only
    if [[ "$DISTRO" == "fedora" ]]; then
        ask_hostname
    fi

    # Ubuntu's GNOME desktop is already installed by this package.
    if [[ "$DISTRO" == "ubuntu" ]] &&
       dpkg-query -W -f='${db:Status-Status}' ubuntu-desktop-minimal 2>/dev/null |
           grep -qx "installed"; then
        DESKTOP_CHOICE="2"
        echo "Ubuntu GNOME is already installed; skipping desktop selection."
    else
        ask_desktop
    fi

    if [[ "$DISTRO" == "ubuntu" ]]; then
        BROWSERS=("1" "3")
    else
        ask_browsers
    fi

    # Ubuntu uses Snap applications instead of Flatpak.
    if [[ "$DISTRO" == "ubuntu" ]]; then
        INSTALL_FLATPAK="n"
    else
        INSTALL_FLATPAK="y"
    fi

    ask_office
    if [[ "$DISTRO" != "ubuntu" ]]; then
        ask_distrobox
    fi
    if [[ "$DISTROBOX" == "y" ]]; then
        INSTALL_VSCODE="N"
    else
        ask_vscode
    fi
    ask_fastgate
    ask_hardening
}

###############################################
# Arch installer
###############################################

run_arch_installer_questions() {

    NEW_HOSTNAME=""
    GIT_USER_EMAIL="${GIT_USER_EMAIL:-}"
    DISTROBOX="${DISTROBOX:-}"

    if [[ -z "${DESKTOP_CHOICE:-}" ]]; then
        ask_desktop
    else
        [[ "$DESKTOP_CHOICE" =~ ^[01]$ ]] ||
            { echo "ERROR: Invalid desktop choice: $DESKTOP_CHOICE" >&2; exit 1; }
    fi

    if [[ -z "${BROWSER_SELECTION:-}" ]]; then
        ask_browsers
    else
        VALID=true
        IFS=',' read -ra BROWSERS <<< "$BROWSER_SELECTION"
        for browser in "${BROWSERS[@]}"; do
            browser="${browser// /}"
            [[ "$browser" =~ ^[123]$ ]] || VALID=false
        done
        $VALID || { echo "ERROR: Invalid browser selection: $BROWSER_SELECTION" >&2; exit 1; }
    fi

    if [[ -z "${BROWSERS[*]:-}" ]]; then
        IFS=',' read -ra BROWSERS <<< "$BROWSER_SELECTION"
    fi

    INSTALL_FLATPAK="${INSTALL_FLATPAK:-y}"
    [[ "$INSTALL_FLATPAK" =~ ^[YyNn]$ ]] ||
        { echo "ERROR: Invalid Flatpak choice: $INSTALL_FLATPAK" >&2; exit 1; }

    if [[ -z "${INSTALL_OFFICE:-}" ]]; then
        ask_office
    else
        [[ "$INSTALL_OFFICE" =~ ^[123]$ ]] ||
            { echo "ERROR: Invalid office suite choice: $INSTALL_OFFICE" >&2; exit 1; }
    fi

    if [[ -z "${DISTROBOX:-}" ]]; then
        ask_distrobox
    else
        [[ "$DISTROBOX" =~ ^[YyNn]$ ]] ||
            { echo "ERROR: Invalid Distrobox choice: $DISTROBOX" >&2; exit 1; }
        DISTROBOX="${DISTROBOX,,}"
    fi

    if [[ "$DISTROBOX" == "y" ]]; then
        INSTALL_VSCODE="n"
    elif [[ -z "${INSTALL_VSCODE:-}" ]]; then
        ask_vscode
    else
        [[ "$INSTALL_VSCODE" =~ ^[YyNn]$ ]] ||
            { echo "ERROR: Invalid Visual Studio Code choice: $INSTALL_VSCODE" >&2; exit 1; }
    fi

    if [[ -z "${RUN_FASTGATE:-}" ]]; then
        ask_fastgate
    else
        [[ "$RUN_FASTGATE" =~ ^[YyNn]$ ]] ||
            { echo "ERROR: Invalid Fastgate choice: $RUN_FASTGATE" >&2; exit 1; }
        if [[ "$RUN_FASTGATE" =~ ^[Yy]$ ]]; then
            ask_fastgate_credentials
        fi
    fi

    if [[ -z "${RUN_HARDENING:-}" ]]; then
        ask_hardening
    else
        [[ "$RUN_HARDENING" =~ ^[YyNn]$ ]] ||
            { echo "ERROR: Invalid hardening choice: $RUN_HARDENING" >&2; exit 1; }
    fi

    export DESKTOP_CHOICE BROWSERS INSTALL_FLATPAK INSTALL_OFFICE DISTROBOX
    export INSTALL_VSCODE RUN_FASTGATE RUN_HARDENING GIT_USER_EMAIL
}
