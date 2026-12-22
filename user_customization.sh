#!/bin/bash
set -euo pipefail

###############################################
# User validation
###############################################
if [ "$EUID" -eq 0 ]; then
	echo "Do not run as root"
	exit 1
fi

###############################################
# Desktop & Distro selection
###############################################
DESKTOP_CHOICE="${DESKTOP_CHOICE:-${desktop_choice:-}}"
RUN_FASTGATE="${RUN_FASTGATE:-N}"
SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"

case "$DESKTOP_CHOICE" in
	0)
		echo "No desktop selected; skipping desktop-specific configuration."
		;;
	1)
		echo "KDE desktop selected."
		;;
	2)
		echo "GNOME desktop selected."
		;;
	*)
		echo "Invalid desktop choice: '$DESKTOP_CHOICE' (expected 0, 1, or 2)." >&2
		exit 1
		;;
esac

###############################################
# Write if changed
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
# Install file if changed
###############################################
install_if_changed() {
	local src="$1"
	local dst="$2"
	local mode="${3:-644}"

	if [ -f "$dst" ] && cmp -s "$src" "$dst"; then
		return 0
	fi

	install -D -m "$mode" "$src" "$dst"
}

###############################################
# Required paths and folders
###############################################
xdg-user-dirs-update

if [[ "$RUN_FASTGATE" =~ ^[Yy]$ ]]; then
    rm -rf "$HOME/Videos"
    ln -sfn "$HOME/Fastgate/Media/" "$HOME/Videos"
fi

DESKTOP_DIR="$(xdg-user-dir DESKTOP)"

mkdir -p \
	"$HOME/.config" \
	"$HOME/.config/pipewire/pipewire.conf.d"

###############################################
# .desktop files
###############################################
for desktop_file in "$HOME/Git/linux/etc/dot_desktop/"*; do
	[ -f "$desktop_file" ] || continue
	install_if_changed \
		"$desktop_file" \
		"$HOME/.local/share/applications/$(basename "$desktop_file")"
done

###############################################
# ONLYOFFICE Snap launcher
###############################################
if command -v snap >/dev/null 2>&1 && \
   snap list onlyoffice-desktopeditors >/dev/null 2>&1; then

	echo "ONLYOFFICE Snap detected."

	SNAP_DESKTOP_DIR="/var/lib/snapd/desktop/applications"

	ONLYOFFICE_DESKTOP="$(find "$SNAP_DESKTOP_DIR" \
		-maxdepth 1 \
		-type f \
		-iname '*onlyoffice*.desktop' \
		-print -quit 2>/dev/null || true)"

	if [ -n "$ONLYOFFICE_DESKTOP" ]; then

		ONLYOFFICE_CUSTOM="$HOME/.local/share/applications/$(basename "$ONLYOFFICE_DESKTOP")"

		TEMP_DESKTOP="$(mktemp)"

		awk '
			/^Exec=/ {
				print "Exec=snap run onlyoffice-desktopeditors --native-file-dialog --xdg-desktop-portal=default %U"
				next
			}
			{ print }
		' "$ONLYOFFICE_DESKTOP" > "$TEMP_DESKTOP"

		install_if_changed \
			"$TEMP_DESKTOP" \
			"$ONLYOFFICE_CUSTOM"

		rm -f "$TEMP_DESKTOP"

		echo "ONLYOFFICE custom launcher installed."

		if command -v update-desktop-database >/dev/null 2>&1; then
			update-desktop-database "$HOME/.local/share/applications" 2>/dev/null || true
		fi

	fi
fi

###############################################
# Wallpaper
###############################################
if [[ "$RUN_FASTGATE" =~ ^[Yy]$ || "${DISTRO:-}" == "arch" ]] &&
   [[ -f "$HOME/Fastgate/Varie/wall.jpg" ]]; then
    install_if_changed \
        "$HOME/Fastgate/Varie/wall.jpg" \
        "$HOME/Pictures/wall.jpg"
fi

###############################################
# KDE configuration
###############################################
# Config files, desktop icon, autostart entry, widgets and wallpaper are all
# handled by kde_user_customization.sh.
if [ "$DESKTOP_CHOICE" = "1" ] && [ -f "$HOME/Git/linux/kde_user_customization.sh" ]; then
	bash "$HOME/Git/linux/kde_user_customization.sh"
fi

###############################################
# GNOME configuration
###############################################
# (reads the DISTRO variable).
if [ "$DESKTOP_CHOICE" = "2" ] && [ -f "$HOME/Git/linux/gnome_user_customization.sh" ]; then
	bash "$HOME/Git/linux/gnome_user_customization.sh"
fi

###############################################
# Starship
###############################################
grep -qF 'eval "$(starship init bash)"' "$HOME/.bashrc" || \
	echo 'eval "$(starship init bash)"' >> "$HOME/.bashrc"

[ -f "$HOME/Git/linux/etc/starship.toml" ] && \
install_if_changed \
	"$HOME/Git/linux/etc/starship.toml" \
	"$HOME/.config/starship.toml"

###############################################
# PipeWire
###############################################
[ -f "$HOME/Git/linux/etc/speaker-equalizer.conf" ] && \
install_if_changed \
	"$HOME/Git/linux/etc/speaker-equalizer.conf" \
	"$HOME/.config/pipewire/pipewire.conf.d/speaker-equalizer.conf"

###############################################
# MPV
###############################################
if command -v mpv >/dev/null 2>&1; then
	MPV_CONFIG_SRC="$HOME/Git/linux/etc/mpv/mpv.conf"
	if [ -f "$MPV_CONFIG_SRC" ]; then
		install_if_changed "$MPV_CONFIG_SRC" "$HOME/.config/mpv/mpv.conf"
		echo "MPV configuration installed."
	else
		echo "MPV configuration not found: $MPV_CONFIG_SRC" >&2
	fi
fi

###############################################
# Git setup
###############################################
SSH_TEST_REQUIRED=false

if [[ "$RUN_FASTGATE" =~ ^[Yy]$ ]]; then
	if [[ -z "${GIT_USER_EMAIL:-}" ]]; then
		echo "ERROR: Git email is required when Fastgate is enabled." >&2
		exit 1
	fi

	REPO_PATH="$HOME/Git/linux"
	SOURCE_KEY="$HOME/Fastgate/Varie/github/id_ed25519"
	DEST_KEY="$HOME/.ssh/id_ed25519"
	REMOTE_URL="git@github.com:fabry76/linux.git"

	# Fastgate check
	if [ ! -f "$SOURCE_KEY" ]; then
		echo
		echo "SSH key not found:"
		echo "$SOURCE_KEY"
		echo
		echo "Skipping Git setup."
	else
		SSH_TEST_REQUIRED=true

		# SSH directory
		mkdir -p "$HOME/.ssh"
		chmod 700 "$HOME/.ssh"

		# SSH config
		SSH_CONFIG_CONTENT='Host github.com
HostName github.com
User git
IdentityFile ~/.ssh/id_ed25519
IdentitiesOnly yes'
		write_if_changed "$HOME/.ssh/config" "$SSH_CONFIG_CONTENT"
		chmod 600 "$HOME/.ssh/config"

		# Known hosts
		touch "$HOME/.ssh/known_hosts"
		chmod 644 "$HOME/.ssh/known_hosts"
		if ! ssh-keygen -F github.com >/dev/null; then
			ssh-keyscan github.com >> "$HOME/.ssh/known_hosts" 2>/dev/null
			echo "GitHub host key added"
		fi

		# SSH key
		if [ ! -f "$DEST_KEY" ] || ! cmp -s "$SOURCE_KEY" "$DEST_KEY"; then
			cp "$SOURCE_KEY" "$DEST_KEY"
			chmod 600 "$DEST_KEY"
			echo "SSH key installed/updated"
		fi

		# Repository
		if [ ! -d "$REPO_PATH/.git" ]; then
			echo "Repository not found, cloning..."
			mkdir -p "$(dirname "$REPO_PATH")"
			git clone "$REMOTE_URL" "$REPO_PATH"
		fi

		cd "$REPO_PATH"
		echo "Inside repository: $(pwd)"

		# Git config
		git config --global user.name "fabry76"
		git config --global user.email "$GIT_USER_EMAIL"

		# Remote setup
		if git remote get-url origin >/dev/null 2>&1; then
			git remote set-url origin "$REMOTE_URL"
		else
			git remote add origin "$REMOTE_URL"
		fi

	fi
fi

###############################################
# LibreWolf (Flatpak) overrides
###############################################
# Runs after Git setup so a freshly cloned repository is already available.
# No need to launch LibreWolf first: missing folders are created.
if [[ "${INSTALL_FLATPAK:-n}" =~ ^[Yy]$ ]]; then
	LIBREWOLF_SRC="$HOME/Git/linux/etc/librewolf.overrides.cfg"
	LIBREWOLF_DST="$HOME/.var/app/io.gitlab.librewolf-community/.librewolf/librewolf.overrides.cfg"

	if [ -f "$LIBREWOLF_SRC" ]; then
		install_if_changed "$LIBREWOLF_SRC" "$LIBREWOLF_DST"
		echo "LibreWolf overrides installed."
	else
		echo "LibreWolf overrides not found: $LIBREWOLF_SRC"
	fi
fi

###############################################
# Distrobox
###############################################
if [[ "${DISTROBOX:-n}" == "y" ]]; then
	bash "$SCRIPT_DIR/distrobox.sh"
fi

###############################################
# SSH connection test
###############################################
if [[ "$SSH_TEST_REQUIRED" == true ]]; then
	echo "Testing SSH connection..."
	ssh -o BatchMode=yes -T git@github.com || true
	echo "Git setup completed."
fi

###############################################
# Done
###############################################
echo "User customization completed."