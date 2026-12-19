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

        if [[ "${ID:-}" == "ubuntu" ]] && command -v snap >/dev/null 2>&1; then
            if snap list code >/dev/null 2>&1; then
                echo "VS Code Snap is already installed."
            else
                snap install --classic code
            fi
            exit 0
        fi

        install -d -m 0755 /etc/apt/keyrings

        TMP_VSCODE_KEY="$(mktemp)"
        trap 'rm -f "$TMP_VSCODE_KEY"' EXIT

        curl -fsSL https://packages.microsoft.com/keys/microsoft.asc | \
            gpg --batch --yes --dearmor --output "$TMP_VSCODE_KEY"

        VSCODE_KEY="/etc/apt/keyrings/microsoft-vscode.gpg"
        if [[ ! -f "$VSCODE_KEY" ]] || ! cmp -s "$TMP_VSCODE_KEY" "$VSCODE_KEY"; then
            install -m 0644 "$TMP_VSCODE_KEY" "$VSCODE_KEY"
        fi

        write_if_changed /etc/apt/sources.list.d/vscode.sources "$(cat <<'EOF'
Types: deb
URIs: https://packages.microsoft.com/repos/code
Suites: stable
Components: main
Architectures: amd64
Signed-By: /etc/apt/keyrings/microsoft-vscode.gpg
EOF
)"

        echo "code code/add-microsoft-repo boolean false" | debconf-set-selections
        apt-get update
        apt-get install -y code
        ;;

    dnf)
        if ! command -v dnf >/dev/null 2>&1; then
            echo "ERROR: dnf is not available on this system." >&2
            exit 1
        fi

        curl -fsSL https://packages.microsoft.com/keys/microsoft.asc | rpm --import -

        write_if_changed /etc/yum.repos.d/vscode.repo "$(cat <<'EOF'
[vscode-yum]
name=Visual Studio Code
baseurl=https://packages.microsoft.com/yumrepos/vscode/
enabled=1
gpgcheck=1
repo_gpgcheck=0
gpgkey=https://packages.microsoft.com/keys/microsoft.asc
EOF
)"

        dnf makecache --refresh

        if ! rpm -q code &>/dev/null; then
            dnf install -y code
        else
            echo "VS Code already installed"
        fi
        ;;
    pacman)
        SKIP_INSTALL=true
        echo "Visual Studio Code is not available through Arch repositories."
        echo "Skipping Visual Studio Code installation on Arch."
        ;;
esac

if [[ "$SKIP_INSTALL" == false ]]; then
    echo "VS Code installation completed using $PACKAGE_MANAGER."
fi
