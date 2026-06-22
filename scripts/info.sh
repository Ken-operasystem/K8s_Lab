#!/usr/bin/env bash
# =============================================================================
# info.sh — Secure GitOps Lab: Platform Info & Health Summary
# =============================================================================
# Read-only. Prints URLs, retrieves credentials, shows cluster + app status.
# Called automatically by start-lab.sh and can be run standalone at any time:
#   bash scripts/info.sh
# =============================================================================
set -uo pipefail

# ── Colours ──────────────────────────────────────────────────────────────────
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
RED='\033[0;31m'
BLUE='\033[0;34m'
CYAN='\033[0;36m'
BOLD='\033[1m'
NC='\033[0m'

OK="${GREEN}[OK]${NC}"
WARN="${YELLOW}[WARN]${NC}"
ERR="${RED}[ERROR]${NC}"

# ── Helpers ───────────────────────────────────────────────────────────────────
cmd_ok()  { command -v "$1" >/dev/null 2>&1; }

# check_port PORT  →  prints [OK] or [WARN]
check_port() {
  local port="$1" label="$2"
  if ss -ltn 2>/dev/null | grep -q ":${port} " || \
     ss -ltn 2>/dev/null | grep -q ":${port}$"; then
    echo -e "  ${OK}   ${label} (port ${port} open)"
  else
    echo -e "  ${WARN} ${label} (port ${port} not listening)"
  fi
}

# http_check URL LABEL  →  prints [OK]/[WARN] based on HTTP response
http_check() {
  local url="$1" label="$2"
  if curl -sf --max-time 4 -o /dev/null "${url}" 2>/dev/null; then
    echo -e "  ${OK}   ${label}"
  else
    echo -e "  ${WARN} ${label} (no response at ${url})"
  fi
}

# kube_ok  →  returns 0 if kubectl can reach the cluster
kube_ok() {
  cmd_ok kubectl && kubectl cluster-info >/dev/null 2>&1
}

# ── Header ────────────────────────────────────────────────────────────────────
echo ""
echo -e "${BOLD}╔══════════════════════════════════════════════════════════════╗${NC}"
echo -e "${BOLD}║   🔐 Secure GitOps Lab — Platform Info                       ║${NC}"
echo -e "${BOLD}╚══════════════════════════════════════════════════════════════╝${NC}"
echo ""

# ── Section 1: Platform Access URLs ──────────────────────────────────────────
echo -e "${BOLD}${CYAN}━━  Platform Access URLs  ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━${NC}"
echo ""
echo -e "  ${BOLD}Service          URL                           Notes${NC}"
echo -e "  ──────────────   ────────────────────────────  ──────────────────────"
echo -e "  Jenkins          http://localhost:8081          CI/CD pipelines"
echo -e "  Harbor           http://localhost:8082          Container registry"
echo -e "  Argo CD          https://localhost:8083         GitOps (port-forward)"
echo -e "  Keycloak         http://localhost:8084          Identity provider (port-forward)"
echo -e "  APISIX Gateway   http://localhost:9088          App traffic entry"
echo -e "  APISIX Admin     http://localhost:9180          Admin API (internal)"
echo ""
echo -e "  ${BOLD}App smoke-test:${NC}"
echo -e "    curl -i -H \"Host: secure-lab.local\" http://localhost:9088/"
echo -e "    curl -s  -H \"Host: secure-lab.local\" http://localhost:9088/healthz"
echo ""

# ── Section 2: Port-forward health ───────────────────────────────────────────
echo -e "${BOLD}${CYAN}━━  Active Port-forwards  ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━${NC}"
echo ""
check_port 8081 "Jenkins UI"
check_port 8082 "Harbor UI"
check_port 8083 "Argo CD UI"
check_port 8084 "Keycloak UI"
check_port 9088 "APISIX Gateway"
check_port 9180 "APISIX Admin API"
echo ""

# ── Section 3: Credential Retrieval ──────────────────────────────────────────
echo -e "${BOLD}${CYAN}━━  Credentials  ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━${NC}"
echo ""

# Harbor — static default (set during setup)
echo -e "  ${BOLD}Harbor${NC}"
echo -e "  ${OK}   Username : admin"
echo -e "  ${OK}   Password : Harbor12345  (set in 02-setup-harbor.sh)"
echo ""

# Jenkins — read from container filesystem
echo -e "  ${BOLD}Jenkins${NC}"
JENKINS_PASS=""
if cmd_ok docker; then
  if docker ps --format '{{.Names}}' 2>/dev/null | grep -q "jenkins-secure-lab"; then
    JENKINS_PASS="$(docker exec jenkins-secure-lab \
      cat /var/jenkins_home/secrets/initialAdminPassword 2>/dev/null || true)"
  fi
fi
if [ -n "${JENKINS_PASS}" ]; then
  echo -e "  ${OK}   Username  : admin"
  echo -e "  ${OK}   Init pass : ${JENKINS_PASS}"
  echo -e "          (paste this into the Jenkins setup wizard on first login)"
else
  echo -e "  ${WARN} Container 'jenkins-secure-lab' not running or password already cleared."
  echo -e "         If first-time setup, start lab then check:"
  echo -e "         docker exec jenkins-secure-lab cat /var/jenkins_home/secrets/initialAdminPassword"
fi
echo ""

# Argo CD — read from k8s secret
echo -e "  ${BOLD}Argo CD${NC}"
ARGOCD_PASS=""
if kube_ok; then
  ARGOCD_PASS="$(kubectl -n argocd get secret argocd-initial-admin-secret \
    -o jsonpath='{.data.password}' 2>/dev/null | base64 -d 2>/dev/null || true)"
fi
if [ -n "${ARGOCD_PASS}" ]; then
  echo -e "  ${OK}   Username : admin"
  echo -e "  ${OK}   Password : ${ARGOCD_PASS}"
  echo -e "          (from secret: argocd/argocd-initial-admin-secret)"
else
  echo -e "  ${WARN} Cannot retrieve — cluster not reachable or secret not present."
  echo -e "         When cluster is running:"
  echo -e "         kubectl -n argocd get secret argocd-initial-admin-secret \\"
  echo -e "           -o jsonpath='{.data.password}' | base64 -d && echo"
fi
echo ""

# Keycloak — static default set during setup
echo -e "  ${BOLD}Keycloak${NC}"
echo -e "  ${OK}   Username : admin"
echo -e "  ${OK}   Password : admin  (lab default — change for production)"
echo ""

# ── Section 4: Cluster Status ─────────────────────────────────────────────────
echo -e "${BOLD}${CYAN}━━  Cluster Status  ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━${NC}"
echo ""
if kube_ok; then
  echo -e "  ${OK}   kubectl connected"
  echo ""
  echo -e "  ${BOLD}Nodes:${NC}"
  kubectl get nodes --no-headers 2>/dev/null | while IFS= read -r line; do
    status=$(echo "$line" | awk '{print $2}')
    name=$(echo "$line" | awk '{print $1}')
    if [ "$status" = "Ready" ]; then
      echo -e "  ${OK}   ${name} — ${status}"
    else
      echo -e "  ${WARN} ${name} — ${status}"
    fi
  done
else
  echo -e "  ${WARN} kubectl cannot reach cluster (is it started?)"
  echo -e "         Run: bash scripts/start-lab.sh"
fi
echo ""

# ── Section 5: Application Status ────────────────────────────────────────────
echo -e "${BOLD}${CYAN}━━  Application Status  ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━${NC}"
echo ""
if kube_ok; then
  # Argo CD sync state
  ARGOCD_SYNC="$(kubectl get applications -n argocd secure-lab-app \
    -o jsonpath='{.status.sync.status}' 2>/dev/null || true)"
  ARGOCD_HEALTH="$(kubectl get applications -n argocd secure-lab-app \
    -o jsonpath='{.status.health.status}' 2>/dev/null || true)"
  if [ -n "${ARGOCD_SYNC}" ]; then
    echo -e "  ${BOLD}Argo CD — secure-lab-app:${NC}"
    if [ "${ARGOCD_SYNC}" = "Synced" ]; then
      echo -e "  ${OK}   Sync   : ${ARGOCD_SYNC}"
    else
      echo -e "  ${WARN} Sync   : ${ARGOCD_SYNC}"
    fi
    if [ "${ARGOCD_HEALTH}" = "Healthy" ]; then
      echo -e "  ${OK}   Health : ${ARGOCD_HEALTH}"
    else
      echo -e "  ${WARN} Health : ${ARGOCD_HEALTH:-Unknown}"
    fi
  else
    echo -e "  ${WARN} Argo CD Application 'secure-lab-app' not found yet."
    echo -e "         Apply it with: kubectl apply -f secure-lab-gitops/argocd/demo-app-application.yaml"
  fi
  echo ""

  # Pod status
  echo -e "  ${BOLD}Pods (secure-lab namespace):${NC}"
  POD_COUNT="$(kubectl get pods -n secure-lab --no-headers 2>/dev/null | wc -l || echo 0)"
  if [ "${POD_COUNT}" -gt 0 ]; then
    kubectl get pods -n secure-lab --no-headers 2>/dev/null | while IFS= read -r line; do
      pod_status=$(echo "$line" | awk '{print $3}')
      pod_name=$(echo "$line"  | awk '{print $1}')
      ready=$(echo "$line" | awk '{print $2}')
      if [ "$pod_status" = "Running" ]; then
        echo -e "  ${OK}   ${pod_name}  ${ready}  ${pod_status}"
      else
        echo -e "  ${WARN} ${pod_name}  ${ready}  ${pod_status}"
      fi
    done
  else
    echo -e "  ${WARN} No pods found in secure-lab namespace."
  fi
else
  echo -e "  ${WARN} Cluster not reachable — skipping application status."
fi
echo ""

# ── Section 6: HTTP Smoke Tests ───────────────────────────────────────────────
echo -e "${BOLD}${CYAN}━━  HTTP Smoke Tests  ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━${NC}"
echo ""
http_check "http://localhost:8081/login"          "Jenkins web UI"
http_check "http://localhost:8082/api/v2.0/health" "Harbor API health"
# Argo CD uses HTTPS with self-signed cert — skip TLS verify
if curl -sfk --max-time 4 -o /dev/null "https://localhost:8083" 2>/dev/null; then
  echo -e "  ${OK}   Argo CD web UI"
else
  echo -e "  ${WARN} Argo CD web UI (not reachable at https://localhost:8083)"
fi
http_check "http://localhost:8084"                "Keycloak web UI"
# App via APISIX gateway
if curl -sf --max-time 4 -o /dev/null \
    -H "Host: secure-lab.local" "http://localhost:9088/healthz" 2>/dev/null; then
  echo -e "  ${OK}   secure-lab-app /healthz via APISIX"
else
  echo -e "  ${WARN} secure-lab-app /healthz not reachable via APISIX (port 9088)"
fi
echo ""

# ── Footer ────────────────────────────────────────────────────────────────────
echo -e "${BOLD}${CYAN}━━  Quick Reference  ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━${NC}"
echo ""
echo -e "  Start lab     :  bash scripts/start-lab.sh"
echo -e "  Stop lab      :  bash scripts/stop-lab.sh"
echo -e "  Full health   :  bash scripts/check-all.sh"
echo -e "  This screen   :  bash scripts/info.sh"
echo -e "  Troubleshoot  :  docs/TROUBLESHOOTING.md"
echo ""
echo -e "${BOLD}╚══════════════════════════════════════════════════════════════╝${NC}"
echo ""
