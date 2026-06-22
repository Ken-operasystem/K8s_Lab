#!/usr/bin/env bash
set -euo pipefail

# =============================================================================
# stop-lab.sh - Stop Secure GitOps Lab
# =============================================================================
# Stop lab without deleting data:
# - Stop kubectl port-forwards
# - Stop k3d cluster
# - Stop Jenkins
# - Stop Harbor
# =============================================================================

CLUSTER_NAME="secure-gitops"
HARBOR_DIR="${HOME}/harbor-installer/harbor"
JENKINS_CONTAINER="jenkins-secure-lab"
PF_DIR="/tmp/secure-lab-portforwards"

GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m'

info() { echo -e "${BLUE}[INFO]${NC} $1"; }
ok() { echo -e "${GREEN}[OK]${NC} $1"; }
warn() { echo -e "${YELLOW}[WARN]${NC} $1"; }

stop_port_forwards() {
  info "Stopping kubectl port-forwards..."

  if [[ -d "${PF_DIR}" ]]; then
    for pidfile in "${PF_DIR}"/*.pid; do
      [[ -f "${pidfile}" ]] || continue
      kill "$(cat "${pidfile}")" 2>/dev/null || true
      rm -f "${pidfile}"
    done
  fi

  pkill -f "kubectl port-forward.*apisix" 2>/dev/null || true
  pkill -f "kubectl port-forward.*argocd" 2>/dev/null || true
  pkill -f "kubectl port-forward.*keycloak" 2>/dev/null || true

  ok "Port-forwards stopped"
}

stop_k3d() {
  if k3d cluster list "${CLUSTER_NAME}" >/dev/null 2>&1; then
    info "Stopping k3d cluster: ${CLUSTER_NAME}"
    k3d cluster stop "${CLUSTER_NAME}" || true
    ok "k3d cluster stopped"
  else
    warn "k3d cluster not found: ${CLUSTER_NAME}"
  fi
}

stop_jenkins() {
  if docker ps -a --format '{{.Names}}' | grep -qx "${JENKINS_CONTAINER}"; then
    info "Stopping Jenkins..."
    docker stop "${JENKINS_CONTAINER}" >/dev/null 2>&1 || true
    ok "Jenkins stopped"
  else
    warn "Jenkins container not found: ${JENKINS_CONTAINER}"
  fi
}

stop_harbor() {
  if [[ -d "${HARBOR_DIR}" ]]; then
    info "Stopping Harbor..."
    cd "${HARBOR_DIR}"
    docker compose stop || true
    ok "Harbor stopped"
  else
    warn "Harbor directory not found: ${HARBOR_DIR}"
  fi
}

print_status() {
  echo
  echo "================ RUNNING CONTAINERS ================"
  docker ps --format "table {{.Names}}\t{{.Status}}\t{{.Ports}}" || true
  echo "===================================================="
}

main() {
  stop_port_forwards
  stop_k3d
  stop_jenkins
  stop_harbor
  print_status

  echo
  ok "Lab stopped without deleting data"
  echo
  echo "Do NOT run these if you only want to pause lab:"
  echo "  docker compose down -v"
  echo "  k3d cluster delete secure-gitops"
  echo "  docker rm ..."
}

main "$@"
