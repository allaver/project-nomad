#!/bin/bash

# Project N.O.M.A.D. Update Script

# Script                | Project N.O.M.A.D. Update Script
# Version               | 1.0.1
# Author                | Crosstalk Solutions, LLC
# Website               | https://crosstalksolutions.com

RESET='\033[0m'
YELLOW='\033[1;33m'
WHITE_R='\033[39m'
GRAY_R='\033[39m'
RED='\033[1;31m'
GREEN='\033[1;32m'

DISTRO_FAMILY=''
PKG_MANAGER=''

header_red() {
  echo -e "${RED}#########################################################################${RESET}\\n"
}

check_has_sudo() {
  if sudo -n true 2>/dev/null; then
    echo -e "${GREEN}#${RESET} User has sudo permissions.\\n"
  else
    echo "User does not have sudo permissions"
    header_red
    echo -e "${RED}#${RESET} This script requires sudo permissions to run. Please run the script with sudo.\\n"
    echo -e "${RED}#${RESET} For example: sudo bash $(basename "$0")"
    exit 1
  fi
}

check_is_bash() {
  if [[ -z "$BASH_VERSION" ]]; then
    header_red
    echo -e "${RED}#${RESET} This script requires bash to run. Please run the script using bash.\\n"
    echo -e "${RED}#${RESET} For example: bash $(basename "$0")"
    exit 1
  fi
  echo -e "${GREEN}#${RESET} This script is running in bash.\\n"
}

# Parses /etc/os-release and sets DISTRO_FAMILY and PKG_MANAGER.
# Handles derivatives via ID_LIKE (e.g. CachyOS -> arch, Mint -> debian).
detect_distro() {
  if [[ ! -f /etc/os-release ]]; then
    header_red
    echo -e "${RED}#${RESET} Cannot detect OS — /etc/os-release not found.\\n"
    echo -e "${RED}#${RESET} This script supports Debian/Ubuntu, Arch Linux, and RHEL/Fedora families."
    exit 1
  fi

  local os_id os_id_like
  os_id=$(grep '^ID=' /etc/os-release | cut -d= -f2 | tr -d '"' | tr '[:upper:]' '[:lower:]')
  os_id_like=$(grep '^ID_LIKE=' /etc/os-release | cut -d= -f2 | tr -d '"' | tr '[:upper:]' '[:lower:]')

  if [[ "$os_id" == "arch" || "$os_id_like" == *"arch"* ]]; then
    DISTRO_FAMILY="arch"; PKG_MANAGER="pacman"
  elif [[ "$os_id" == "debian" || "$os_id" == "ubuntu" || "$os_id_like" == *"debian"* || "$os_id_like" == *"ubuntu"* ]]; then
    DISTRO_FAMILY="debian"; PKG_MANAGER="apt-get"
  elif [[ "$os_id" == "fedora" || "$os_id" == "rhel" || "$os_id" == "centos" || \
          "$os_id_like" == *"fedora"* || "$os_id_like" == *"rhel"* || "$os_id_like" == *"centos"* ]]; then
    DISTRO_FAMILY="rhel"; PKG_MANAGER="dnf"
  else
    header_red
    echo -e "${RED}#${RESET} Unsupported Linux distribution: ${os_id}\\n"
    echo -e "${RED}#${RESET} This script supports Debian/Ubuntu, Arch Linux, and RHEL/Fedora families."
    exit 1
  fi
}

check_os() {
  detect_distro
  echo -e "${GREEN}#${RESET} Detected OS family: ${DISTRO_FAMILY} (package manager: ${PKG_MANAGER})\\n"
}

get_update_confirmation(){
  read -p "This script will update Project N.O.M.A.D. and its dependencies on your machine. No data loss is expected, but you should always back up your data before proceeding. Are you sure you want to continue? (y/n): " choice
  case "$choice" in
    y|Y ) echo -e "${GREEN}#${RESET} User chose to continue with the update." ;;
    n|N ) echo -e "${RED}#${RESET} User chose not to continue with the update."; exit 0 ;;
    * )   echo "Invalid Response. User chose not to continue."; exit 0 ;;
  esac
}

ensure_docker_installed_and_running() {
  if ! command -v docker &> /dev/null; then
    echo -e "${RED}#${RESET} Docker is not installed. This is unexpected, as Project N.O.M.A.D. requires Docker to run. Did you mean to use the install script instead of the update script?"
    exit 1
  fi

  if ! systemctl is-active --quiet docker; then
    echo -e "${RED}#${RESET} Docker is not running. Attempting to start Docker..."
    sudo systemctl start docker
    if ! systemctl is-active --quiet docker; then
      echo -e "${RED}#${RESET} Failed to start Docker. Please start Docker and try again."
      exit 1
    fi
  fi
}

ensure_docker_compose_file_exists() {
  if [ ! -f "/opt/project-nomad/compose.yml" ]; then
    echo -e "${RED}#${RESET} compose.yml file not found. Please ensure it exists at /opt/project-nomad/compose.yml."
    exit 1
  fi
}

force_recreate() {
  echo -e "${YELLOW}#${RESET} Pulling the latest Docker images..."
  if ! docker compose -p project-nomad -f /opt/project-nomad/compose.yml pull; then
    echo -e "${RED}#${RESET} Failed to pull the latest Docker images. Please check your network connection and the Docker registry status, then try again."
    exit 1
  fi

  echo -e "${YELLOW}#${RESET} Forcing recreation of containers..."
  if ! docker compose -p project-nomad -f /opt/project-nomad/compose.yml up -d --force-recreate; then
    echo -e "${RED}#${RESET} Failed to recreate containers. Please check the Docker logs for more details."
    exit 1
  fi
}

# Uses iproute2 ('ip' command) — present on all supported distro families.
# 'hostname -I' is NOT used: it requires GNU inetutils which is optional/absent
# on minimal Arch (e.g. CachyOS) and RHEL installs.
get_local_ip() {
  local_ip_address=$(ip route get 1.1.1.1 2>/dev/null \
    | awk '/src/ { for(i=1;i<=NF;i++) if($i=="src") { print $(i+1); exit } }')

  if [[ -z "$local_ip_address" ]]; then
    local_ip_address=$(ip -4 addr show 2>/dev/null \
      | awk '/inet / && !/127\.0\.0\.1/ { gsub(/\/.*/, "", $2); print $2; exit }')
  fi

  if [[ -z "$local_ip_address" ]]; then
    echo -e "${RED}#${RESET} Unable to determine local IP address. Please check your network configuration."
    # Non-critical for update — don't exit
  fi
}

success_message() {
  echo -e "${GREEN}#${RESET} Project N.O.M.A.D update completed successfully!\\n"
  echo -e "${GREEN}#${RESET} Installation files are located at /opt/project-nomad\\n\n"
  echo -e "${GREEN}#${RESET} You can now access the management interface at http://localhost:8080 or http://${local_ip_address}:8080\\n"
  echo -e "${GREEN}#${RESET} Thank you for supporting Project N.O.M.A.D!\\n"
}

# Pre-flight checks
check_os
check_is_bash
check_has_sudo

# Main update
get_update_confirmation
ensure_docker_installed_and_running
ensure_docker_compose_file_exists
force_recreate
get_local_ip
success_message
