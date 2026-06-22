#!/usr/bin/env bash
set -euo pipefail

###############################################################################
# 00-prerequisites.sh
# ---------------------------------------------------------------------------
# Check and install all prerequisites for the Secure GitOps Learning Lab.
#
# Required tools: docker, kubectl, k3d, helm, argocd, jq, yq, curl
#
# This script:
#   1. Detects the current environment (WSL2 + Docker Desktop)
#   2. Checks each tool; installs ONLY if missing
#   3. Verifies Docker Desktop WSL2 backend is running
#   4. Prints a summary of all tool versions
#
# Safe to run multiple times (idempotent).
###############################################################################

# ---------------------------------------------------------------------------
# Color helpers
# ---------------------------------------------------------------------------
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
CYAN='\033[0;36m'
NC='\033[0m' # No Color

info()    { echo -e "${BLUE}[INFO]${NC}  $*"; }
success() { echo -e "${GREEN}[OK]${NC}    $*"; }
warn()    { echo -e "${YELLOW}[WARN]${NC}  $*"; }
error()   { echo -e "${RED}[ERROR]${NC} $*"; }
header()  { echo -e "\n${CYAN}━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━${NC}"; echo -e "${CYAN}  $*${NC}"; echo -e "${CYAN}━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━${NC}"; }

# ---------------------------------------------------------------------------
# Placeholder variables – replace with your actual values when needed
# ---------------------------------------------------------------------------
# YOUR_GROUP          – GitLab group / namespace
# YOUR_TOKEN          – GitLab personal access token
# YOUR_SECRET         – Generic secret placeholder
# YOUR_HARBOR_HOST    – Harbor registry host (default: localhost:8082)
# YOUR_KEYCLOAK_CLIENT_SECRET – Keycloak OIDC client secret

# ---------------------------------------------------------------------------
# Helper: check if a command exists
# ---------------------------------------------------------------------------
command_exists() {
  command -v "$1" &>/dev/null
}

# ---------------------------------------------------------------------------
# Helper: install a missing tool
# ---------------------------------------------------------------------------
install_tool() {
  local tool="$1"
  case "$tool" in
    docker)
      error "Docker is NOT installed or not accessible in WSL2."
      error "Please install Docker Desktop for Windows and enable the WSL2 backend."
      error "  → https://docs.docker.com/desktop/install/windows-install/"
      error "After installation, ensure 'Use the WSL 2 based engine' is checked in Settings."
      return 1
      ;;

    kubectl)
      info "Installing kubectl …"
      curl -fsSL "https://dl.k8s.io/release/$(curl -fsSL https://dl.k8s.io/release/stable.txt)/bin/linux/amd64/kubectl" \
        -o /tmp/kubectl
      chmod +x /tmp/kubectl
      sudo mv /tmp/kubectl /usr/local/bin/kubectl
      success "kubectl installed."
      ;;

    k3d)
      info "Installing k3d …"
      curl -fsSL https://raw.githubusercontent.com/k3d-io/k3d/main/install.sh | bash
      success "k3d installed."
      ;;

    helm)
      info "Installing Helm …"
      curl -fsSL https://raw.githubusercontent.com/helm/helm/main/scripts/get-helm-3 | bash
      success "Helm installed."
      ;;

    argocd)
      info "Installing Argo CD CLI …"
      local argocd_version
      argocd_version=$(curl -fsSL https://api.github.com/repos/argoproj/argo-cd/releases/latest | grep tag_name | cut -d '"' -f 4)
      curl -fsSL -o /tmp/argocd "https://github.com/argoproj/argo-cd/releases/download/${argocd_version}/argocd-linux-amd64"
      chmod +x /tmp/argocd
      sudo mv /tmp/argocd /usr/local/bin/argocd
      success "argocd CLI installed (${argocd_version})."
      ;;

    jq)
      info "Installing jq …"
      sudo apt-get update -qq && sudo apt-get install -yqq jq
      success "jq installed."
      ;;

    yq)
      info "Installing yq …"
      local yq_version
      yq_version=$(curl -fsSL https://api.github.com/repos/mikefarah/yq/releases/latest | grep tag_name | cut -d '"' -f 4)
      curl -fsSL -o /tmp/yq "https://github.com/mikefarah/yq/releases/download/${yq_version}/yq_linux_amd64"
      chmod +x /tmp/yq
      sudo mv /tmp/yq /usr/local/bin/yq
      success "yq installed (${yq_version})."
      ;;

    curl)
      info "Installing curl …"
      sudo apt-get update -qq && sudo apt-get install -yqq curl
      success "curl installed."
      ;;

    *)
      error "Unknown tool: $tool"
      return 1
      ;;
  esac
}

###############################################################################
# MAIN
###############################################################################
header "Secure GitOps Lab – Prerequisites Check"

# ---------------------------------------------------------------------------
# 1. Detect WSL2 environment
# ---------------------------------------------------------------------------
info "Checking environment …"
if grep -qi microsoft /proc/version 2>/dev/null; then
  success "Running inside WSL2 – good."
else
  warn "This does not appear to be a WSL2 environment."
  warn "Scripts are designed for Windows + WSL2 + Docker Desktop."
fi

# ---------------------------------------------------------------------------
# 2. Check / install each tool
# ---------------------------------------------------------------------------
TOOLS=(curl jq yq docker kubectl k3d helm argocd)
FAILED=0

for tool in "${TOOLS[@]}"; do
  if command_exists "$tool"; then
    success "$tool is already installed."
  else
    warn "$tool is NOT installed. Attempting install …"
    if ! install_tool "$tool"; then
      error "Failed to install $tool. Please install it manually."
      FAILED=$((FAILED + 1))
    fi
  fi
done

# ---------------------------------------------------------------------------
# 3. Verify Docker Desktop WSL2 backend is running
# ---------------------------------------------------------------------------
header "Docker Desktop WSL2 Backend Check"

if command_exists docker; then
  if docker info &>/dev/null; then
    # Check for Docker Desktop specifically
    if docker info 2>/dev/null | grep -qi "docker desktop\|Desktop"; then
      success "Docker Desktop is running with WSL2 backend."
    else
      # Even if not labelled "Desktop", docker is functional – that's fine
      success "Docker daemon is running and accessible."
    fi
  else
    error "Docker CLI exists but the daemon is not running."
    error "Please start Docker Desktop and ensure WSL2 integration is enabled."
    error "  Docker Desktop → Settings → Resources → WSL Integration → Enable for your distro."
    FAILED=$((FAILED + 1))
  fi
else
  error "Docker CLI not found – see instructions above."
  FAILED=$((FAILED + 1))
fi

# ---------------------------------------------------------------------------
# 4. Print versions of all installed tools
# ---------------------------------------------------------------------------
header "Tool Versions"

declare -A VERSION_CMDS=(
  [curl]="curl --version | head -1"
  [jq]="jq --version"
  [yq]="yq --version"
  [docker]="docker --version"
  [kubectl]="kubectl version --client --short 2>/dev/null || kubectl version --client 2>/dev/null | head -1"
  [k3d]="k3d version 2>/dev/null | head -1"
  [helm]="helm version --short 2>/dev/null"
  [argocd]="argocd version --client --short 2>/dev/null || argocd version --client 2>/dev/null | head -1"
)

for tool in "${TOOLS[@]}"; do
  if command_exists "$tool"; then
    version=$(eval "${VERSION_CMDS[$tool]}" 2>/dev/null || echo "unknown")
    info "$(printf '%-10s' "$tool") → $version"
  else
    error "$(printf '%-10s' "$tool") → NOT INSTALLED"
  fi
done

# ---------------------------------------------------------------------------
# 5. Summary
# ---------------------------------------------------------------------------
header "Summary"

if [[ "$FAILED" -eq 0 ]]; then
  success "All prerequisites are satisfied. You are ready to proceed! 🚀"
else
  error "$FAILED prerequisite(s) could not be satisfied."
  error "Please resolve the issues above before continuing."
  exit 1
fi
