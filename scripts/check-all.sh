#!/usr/bin/env bash
set -euo pipefail

# =============================================================================
# check-all.sh - Verify All Lab Components
# =============================================================================
# Checks the status of every component in the lab and prints PASS/FAIL.
# Exit code 0 = all healthy, 1 = at least one failure.
# =============================================================================

# Colors
GREEN='\033[0;32m'
RED='\033[0;31m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
BOLD='\033[1m'
NC='\033[0m'

PASS="${GREEN}[PASS]${NC}"
FAIL="${RED}[FAIL]${NC}"
WARN="${YELLOW}[WARN]${NC}"

FAILURES=0

check() {
  local name="$1"
  local command="$2"
  local url="${3:-}"
  
  if eval "${command}" > /dev/null 2>&1; then
    echo -e "  ${PASS} ${name}"
    [ -n "${url}" ] && echo -e "         URL: ${url}"
  else
    echo -e "  ${FAIL} ${name}"
    [ -n "${url}" ] && echo -e "         URL: ${url}"
    FAILURES=$((FAILURES + 1))
  fi
}

echo ""
echo -e "${BOLD}╔══════════════════════════════════════════════════════════╗${NC}"
echo -e "${BOLD}║     🔍 Secure GitOps Lab - Health Check                  ║${NC}"
echo -e "${BOLD}╚══════════════════════════════════════════════════════════╝${NC}"
echo ""

# Docker
echo -e "${BOLD}Infrastructure:${NC}"
check "Docker Engine" "docker info"
check "Docker Compose" "docker compose version"

# k3d
echo ""
echo -e "${BOLD}Kubernetes:${NC}"
check "k3d cluster (secure-gitops)" "k3d cluster list | grep -q secure-gitops"
check "kubectl connectivity" "kubectl cluster-info"
check "Nodes ready" "kubectl get nodes | grep -q ' Ready'"

# Harbor
echo ""
echo -e "${BOLD}Harbor Registry:${NC}"
check "Harbor health" "curl -sf http://localhost:8082/api/v2.0/health" "http://localhost:8082"
check "Harbor project (secure-lab)" "curl -sf -u admin:Harbor12345 http://localhost:8082/api/v2.0/projects?name=secure-lab | grep -q secure-lab"

# Jenkins
echo ""
echo -e "${BOLD}Jenkins CI:${NC}"
check "Jenkins container" "docker ps --format '{{.Names}}' | grep -q jenkins-secure-lab"
check "Jenkins web UI" "curl -sf http://localhost:8081/login" "http://localhost:8081"

# Argo CD
echo ""
echo -e "${BOLD}Argo CD:${NC}"
check "Argo CD namespace" "kubectl get namespace argocd"
check "Argo CD server" "kubectl get deployment argocd-server -n argocd -o jsonpath='{.status.readyReplicas}' | grep -q '[1-9]'"
check "Argo CD repo-server" "kubectl get deployment argocd-repo-server -n argocd -o jsonpath='{.status.readyReplicas}' | grep -q '[1-9]'"

# APISIX
echo ""
echo -e "${BOLD}APISIX API Gateway:${NC}"
check "APISIX namespace" "kubectl get namespace apisix"
check "APISIX pods" "kubectl get pods -n apisix -l app.kubernetes.io/name=apisix --field-selector=status.phase=Running | grep -q Running"
check "APISIX gateway" "curl -sf -o /dev/null http://localhost:9080" "http://localhost:9080"

# Infisical
echo ""
echo -e "${BOLD}Infisical Operator:${NC}"
check "Infisical namespace" "kubectl get namespace infisical"
check "Infisical operator pod" "kubectl get pods -n infisical --field-selector=status.phase=Running | grep -q Running"

# Keycloak
echo ""
echo -e "${BOLD}Keycloak:${NC}"
check "Keycloak namespace" "kubectl get namespace keycloak"
check "Keycloak deployment" "kubectl get deployment keycloak -n keycloak -o jsonpath='{.status.readyReplicas}' | grep -q '[1-9]'"

# Demo App
echo ""
echo -e "${BOLD}Demo Application:${NC}"
check "secure-lab namespace" "kubectl get namespace secure-lab"
check "secure-lab-app deployment" "kubectl get deployment secure-lab-app -n secure-lab -o jsonpath='{.status.readyReplicas}' | grep -q '[1-9]'"
check "secure-lab-app service" "kubectl get service secure-lab-app -n secure-lab"

# Summary
echo ""
echo -e "${BOLD}━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━${NC}"
if [ "${FAILURES}" -eq 0 ]; then
  echo -e "${GREEN}${BOLD}  ✅ All checks passed!${NC}"
else
  echo -e "${RED}${BOLD}  ❌ ${FAILURES} check(s) failed.${NC}"
  echo -e "  See docs/TROUBLESHOOTING.md for help."
fi
echo -e "${BOLD}━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━${NC}"
echo ""

exit "${FAILURES}"
