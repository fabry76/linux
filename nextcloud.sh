#!/usr/bin/env bash
set -euo pipefail

if [[ "$EUID" -ne 0 ]]; then
    echo "ERROR: This script must be run as root (sudo)." >&2
    exit 1
fi

if [[ ! -r /etc/os-release ]]; then
    echo "ERROR: Cannot identify the distribution: /etc/os-release is unavailable." >&2
    exit 1
fi

. /etc/os-release

write_if_changed() {
    local file="$1"
    local content="$2"

    if [[ -f "$file" ]] && printf "%s" "$content" | cmp -s - "$file"; then
        return 0
    fi

    printf "%s" "$content" > "$file"
}

SKIP_INSTALL=false

case " ${ID:-} ${ID_LIKE:-} " in
    *" debian "*|*" ubuntu "*)
        PACKAGE_MANAGER="apt"
        ;;
    *" fedora "*|*" rhel "*|*" centos "*|*" rocky "*|*" almalinux "*)
        PACKAGE_MANAGER="dnf"
        ;;
    *" arch "*)
        PACKAGE_MANAGER="pacman"
        ;;
    *)
        echo "ERROR: Unsupported distribution: ${ID:-unknown}." >&2
        exit 1
        ;;
esac

case "$PACKAGE_MANAGER" in
    apt)
        if ! command -v apt-get >/dev/null 2>&1; then
            echo "ERROR: apt-get is not available on this system." >&2
            exit 1
        fi

        KEY_URL="https://download.nextcloud.com/office/repo/nextcloud-office.asc"
        KEY_FILE="/etc/apt/keyrings/nextcloud-office.gpg"
        install -d -m 0755 /etc/apt/keyrings

        TMP_KEY="$(mktemp)"
        trap 'rm -f "$TMP_KEY"' EXIT

        curl -fsSL "$KEY_URL" | \
            gpg --batch --yes --dearmor --output "$TMP_KEY"

        if [[ ! -f "$KEY_FILE" ]] || ! cmp -s "$TMP_KEY" "$KEY_FILE"; then
            install -m 0644 "$TMP_KEY" "$KEY_FILE"
        fi

        write_if_changed /etc/apt/sources.list.d/nextcloud-office.sources "$(cat <<'EOF'
Types: deb
URIs: https://download.nextcloud.com/office/repo/deb
Suites: stable
Components: main
Architectures: amd64
Signed-By: /etc/apt/keyrings/nextcloud-office.gpg
EOF
)"

        apt-get update
        apt-get install -y nextcloud-office-nextcloudoffice
        ;;

    dnf)
        if ! command -v dnf >/dev/null 2>&1; then
            echo "ERROR: dnf is not available on this system." >&2
            exit 1
        fi

        REPO_FILE="/etc/yum.repos.d/nextcloud-office.repo"
        GPG_KEY="https://download.nextcloud.com/office/repo/nextcloud-office.asc"

        rpm --import "$GPG_KEY"

        write_if_changed "$REPO_FILE" "$(cat <<'EOF'
[nextcloud-office]
name=Nextcloud Office
baseurl=https://download.nextcloud.com/office/repo/rpm/stable/$basearch
enabled=1
gpgcheck=1
gpgkey=https://download.nextcloud.com/office/repo/nextcloud-office.asc
EOF
)"

        dnf makecache --refresh

        if ! rpm -q nextcloud-office-nextcloudoffice &>/dev/null; then
            dnf install -y nextcloud-office-nextcloudoffice
        else
            echo "Nextcloud Office already installed."
        fi
        ;;
    pacman)
        SKIP_INSTALL=true
        echo "Nextcloud Office is not available through Arch repositories."
        echo "Skipping Nextcloud Office installation on Arch."
        ;;
esac

if [[ "$SKIP_INSTALL" == false ]]; then
    echo "Nextcloud Office installation completed using $PACKAGE_MANAGER."
fi
