#!/usr/bin/env bash
set -euo pipefail

# =============================================================================
# setup-all.sh - Run All Setup Phases
# =============================================================================
# Executes all setup scripts in order (phases 0-7).
# Provides a final summary with all service URLs and credentials.
# =============================================================================

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# Colors
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
RED='\033[0;31m'
BOLD='\033[1m'
NC='\033[0m'

info() { echo -e "${BLUE}[INFO]${NC} $1"; }
success() { echo -e "${GREEN}[OK]${NC} $1"; }
error() { echo -e "${RED}[ERROR]${NC} $1"; }

echo ""
echo -e "${BOLD}╔══════════════════════════════════════════════════════════╗${NC}"
echo -e "${BOLD}║     🔐 Secure GitOps Kubernetes Lab - Full Setup         ║${NC}"
echo -e "${BOLD}╚══════════════════════════════════════════════════════════╝${NC}"
echo ""

PHASES=(
  "00-prerequisites.sh:Phase 0 - Prerequisites Check"
  "01-setup-k3d.sh:Phase 1 - k3d Kubernetes Cluster"
  "02-setup-harbor.sh:Phase 2 - Harbor Container Registry"
  "03-setup-jenkins.sh:Phase 3 - Jenkins CI Server"
  "04-setup-argocd.sh:Phase 4 - Argo CD GitOps"
  "05-setup-apisix.sh:Phase 5 - APISIX API Gateway"
  "06-setup-infisical.sh:Phase 6 - Infisical Secrets Operator"
  "07-setup-keycloak.sh:Phase 7 - Keycloak Identity Provider"
)

FAILED_PHASES=()
START_TIME=$(date +%s)

for phase in "${PHASES[@]}"; do
  SCRIPT="${phase%%:*}"
  LABEL="${phase##*:}"
  
  echo ""
  echo -e "${BOLD}━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━${NC}"
  echo -e "${BOLD}  ${LABEL}${NC}"
  echo -e "${BOLD}━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━${NC}"
  
  if [ -f "${SCRIPT_DIR}/${SCRIPT}" ]; then
    if bash "${SCRIPT_DIR}/${SCRIPT}"; then
      success "${LABEL} completed successfully"
    else
      error "${LABEL} failed!"
      FAILED_PHASES+=("${LABEL}")
      echo -e "${YELLOW}Continuing with next phase...${NC}"
    fi
  else
    error "Script not found: ${SCRIPT}"
    FAILED_PHASES+=("${LABEL}")
  fi
done

END_TIME=$(date +%s)
DURATION=$((END_TIME - START_TIME))

echo ""
echo -e "${BOLD}╔══════════════════════════════════════════════════════════╗${NC}"
echo -e "${BOLD}║           📋 Setup Summary                               ║${NC}"
echo -e "${BOLD}╠══════════════════════════════════════════════════════════╣${NC}"
echo -e "${BOLD}║  Duration: ${DURATION} seconds                              ${NC}"
echo -e "${BOLD}╠══════════════════════════════════════════════════════════╣${NC}"
echo -e "${BOLD}║  Service URLs:                                           ║${NC}"
echo -e "${BOLD}║    Jenkins:   http://localhost:8081                       ║${NC}"
echo -e "${BOLD}║    Harbor:    http://localhost:8082                       ║${NC}"
echo -e "${BOLD}║    Argo CD:   http://localhost:8083 (port-forward)        ║${NC}"
echo -e "${BOLD}║    Keycloak:  http://localhost:8084 (port-forward)        ║${NC}"
echo -e "${BOLD}║    APISIX:    http://localhost:9080                       ║${NC}"
echo -e "${BOLD}╚══════════════════════════════════════════════════════════╝${NC}"
echo ""

if [ ${#FAILED_PHASES[@]} -gt 0 ]; then
  error "The following phases failed:"
  for failed in "${FAILED_PHASES[@]}"; do
    echo -e "  ${RED}✗${NC} ${failed}"
  done
  echo ""
  echo "Run check-all.sh to diagnose issues."
  exit 1
else
  success "All phases completed successfully! 🎉"
  echo ""
  echo "Next steps:"
  echo "  1. Configure Jenkins credentials (see Phase 3 output)"
  echo "  2. Configure Keycloak realm and client (see Phase 7 output)"
  echo "  3. Push app code to GitLab"
  echo "  4. Create Jenkins pipeline"
  echo "  5. Apply Argo CD Application"
  echo ""
  echo "Run './scripts/check-all.sh' to verify all components."
fi
