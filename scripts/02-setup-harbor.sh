#!/usr/bin/env bash
set -euo pipefail

# =============================================================================
# 02-setup-harbor.sh - Setup Harbor Container Registry
# =============================================================================
# Downloads and installs Harbor using the online installer.
# Configures Harbor for HTTP (lab only) on port 8082.
# Creates the 'secure-lab' project and a robot account for CI.
# =============================================================================

HARBOR_VERSION="v2.10.0"
HARBOR_HOST="localhost"
HARBOR_PORT="8082"
HARBOR_ADMIN_PASSWORD="Harbor12345"
HARBOR_DATA_DIR="$HOME/harbor-data"
HARBOR_INSTALL_DIR="$HOME/harbor-installer"
PROJECT_NAME="secure-lab"

# Colors
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
RED='\033[0;31m'
NC='\033[0m'

info() { echo -e "${BLUE}[INFO]${NC} $1"; }
success() { echo -e "${GREEN}[OK]${NC} $1"; }
warn() { echo -e "${YELLOW}[WARN]${NC} $1"; }
error() { echo -e "${RED}[ERROR]${NC} $1"; }

echo "==========================================="
echo "  Phase 2: Setup Harbor Registry"
echo "==========================================="

# Check if Harbor is already running
if curl -sf "http://${HARBOR_HOST}:${HARBOR_PORT}/api/v2.0/health" > /dev/null 2>&1; then
  success "Harbor is already running at http://${HARBOR_HOST}:${HARBOR_PORT}"
  # Still ensure project exists
else
  # Download Harbor installer
  info "Downloading Harbor ${HARBOR_VERSION} online installer..."
  mkdir -p "${HARBOR_INSTALL_DIR}"
  cd "${HARBOR_INSTALL_DIR}"
  
  if [ ! -f "harbor-online-installer-${HARBOR_VERSION}.tgz" ]; then
    curl -sL "https://github.com/goharbor/harbor/releases/download/${HARBOR_VERSION}/harbor-online-installer-${HARBOR_VERSION}.tgz" \
      -o "harbor-online-installer-${HARBOR_VERSION}.tgz"
  fi
  
  tar xzf "harbor-online-installer-${HARBOR_VERSION}.tgz"
  cd harbor
  
  # Configure harbor.yml
  info "Configuring Harbor for HTTP on port ${HARBOR_PORT}..."
  cp harbor.yml.tmpl harbor.yml
  
  # Modify harbor.yml for lab use (HTTP only, custom port)
  sed -i "s|hostname: reg.mydomain.com|hostname: ${HARBOR_HOST}|" harbor.yml
  sed -i "s|port: 80|port: ${HARBOR_PORT}|" harbor.yml
  sed -i "s|harbor_admin_password: Harbor12345|harbor_admin_password: ${HARBOR_ADMIN_PASSWORD}|" harbor.yml
  # Comment out HTTPS section for lab
  sed -i '/^https:/,/private_key:/{s/^/#/}' harbor.yml
  # Set data volume
  sed -i "s|data_volume: /data|data_volume: ${HARBOR_DATA_DIR}|" harbor.yml
  
  # Run Harbor installer
  info "Installing Harbor (this may take a few minutes)..."
  sudo ./install.sh
  
  # Wait for Harbor to be healthy
  info "Waiting for Harbor to be healthy..."
  for i in $(seq 1 60); do
    if curl -sf "http://${HARBOR_HOST}:${HARBOR_PORT}/api/v2.0/health" > /dev/null 2>&1; then
      success "Harbor is healthy!"
      break
    fi
    if [ "$i" -eq 60 ]; then
      error "Harbor failed to start within 60 seconds"
      exit 1
    fi
    sleep 2
  done
fi

# Create project 'secure-lab'
info "Creating project '${PROJECT_NAME}'..."
HTTP_CODE=$(curl -s -o /dev/null -w "%{http_code}" \
  -X POST "http://${HARBOR_HOST}:${HARBOR_PORT}/api/v2.0/projects" \
  -H 'Content-Type: application/json' \
  -u "admin:${HARBOR_ADMIN_PASSWORD}" \
  -d "{\"project_name\": \"${PROJECT_NAME}\", \"public\": false}")

if [ "${HTTP_CODE}" = "201" ]; then
  success "Project '${PROJECT_NAME}' created"
elif [ "${HTTP_CODE}" = "409" ]; then
  warn "Project '${PROJECT_NAME}' already exists"
else
  error "Failed to create project (HTTP ${HTTP_CODE})"
fi

# Create robot account
info "Creating robot account for CI..."
ROBOT_RESPONSE=$(curl -s \
  -X POST "http://${HARBOR_HOST}:${HARBOR_PORT}/api/v2.0/robots" \
  -H 'Content-Type: application/json' \
  -u "admin:${HARBOR_ADMIN_PASSWORD}" \
  -d '{
    "name": "ci-robot",
    "description": "Robot account for Jenkins CI",
    "duration": -1,
    "level": "project",
    "permissions": [{
      "namespace": "'${PROJECT_NAME}'",
      "kind": "project",
      "access": [
        {"resource": "repository", "action": "push"},
        {"resource": "repository", "action": "pull"},
        {"resource": "artifact", "action": "read"},
        {"resource": "tag", "action": "create"}
      ]
    }]
  }')

ROBOT_NAME=$(echo "${ROBOT_RESPONSE}" | jq -r '.name // empty')
ROBOT_SECRET=$(echo "${ROBOT_RESPONSE}" | jq -r '.secret // empty')

if [ -n "${ROBOT_NAME}" ] && [ -n "${ROBOT_SECRET}" ]; then
  success "Robot account created: ${ROBOT_NAME}"
  echo ""
  echo "  ╔══════════════════════════════════════════════════════════╗"
  echo "  ║  SAVE THESE CREDENTIALS FOR JENKINS SETUP              ║"
  echo "  ╠══════════════════════════════════════════════════════════╣"
  echo "  ║  Robot Username: ${ROBOT_NAME}"
  echo "  ║  Robot Secret:   ${ROBOT_SECRET}"
  echo "  ╚══════════════════════════════════════════════════════════╝"
  echo ""
else
  warn "Robot account may already exist or creation failed. Check Harbor UI."
fi

echo ""
success "Harbor setup complete!"
echo "  URL:      http://${HARBOR_HOST}:${HARBOR_PORT}"
echo "  Admin:    admin / ${HARBOR_ADMIN_PASSWORD}"
echo "  Project:  ${PROJECT_NAME}"
# WARNING: In production, Harbor MUST use HTTPS with valid certificates
warn "⚠️  This is HTTP-only configuration for lab use. Production requires HTTPS."
