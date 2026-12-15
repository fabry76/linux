# Linux setup scripts

A collection of Bash installers, setup notes, and configuration files for Linux systems. The scripts install software and apply system or user configuration; the available options vary by distribution.

## Installers

Run the relevant command from the repository root:

| Distribution | Entry point | Purpose |
| --- | --- | --- |
| Arch Linux | `sudo bash arch/arch.sh` | Configure an installed Arch system. |
| Debian | `sudo bash deb/debian.sh` | Install and configure a Debian desktop system. |
| Debian Testing | `sudo bash deb/debian_testing.sh` | Debian Testing variant of the Debian installer. |
| Ubuntu | `sudo bash deb/ubuntu.sh` | Install and configure an Ubuntu desktop system. |
| Fedora | `sudo bash rhel/fedora.sh` | Install and configure a Fedora desktop system. |

The `rhel/` directory currently contains Fedora scripts; it does not imply that the installer supports RHEL. For a manual Arch installation from a live ISO, follow [the Arch installation guide](arch/arch_initial.md) first, then use `arch/arch.sh` on the installed system.

Most installers ask questions about desktop environment and optional software. They require root privileges and may install packages, change system settings, or enable services.

## Repository layout

- `arch/`, `deb/`, and `rhel/` contain distribution-specific installers and helpers.
- `questions.sh`, `update.sh`, `flatpak.sh`, `distrobox.sh`, and `fastgate.sh` provide shared or standalone setup tasks.
- `*_user_customization.sh`, `user_customization.sh`, and `etc/` contain user-session scripts and configuration files.
- `rclone_initial.sh` and `rclone_watch.sh` support the repository's rclone setup.

## Before running

- Choose the entry point for the distribution actually installed; these scripts are not interchangeable.
- Review the scripts before running them and back up important data and configuration.
- The Arch guide includes disk partitioning, formatting, encryption, and bootloader steps. Carefully verify device names before executing those commands, since the wrong target can cause data loss.
