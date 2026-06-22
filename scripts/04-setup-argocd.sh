#!/usr/bin/env bash
set -euo pipefail

# =============================================================================
# 04-setup-argocd.sh - Install Argo CD
# =============================================================================
# Installs Argo CD in the 'argocd' namespace using official manifests.
# Configures port-forward for UI access on localhost:8083.
# =============================================================================

ARGOCD_NAMESPACE="argocd"
ARGOCD_PORT="8083"

# Colors
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m'

info() { echo -e "${BLUE}[INFO]${NC} $1"; }
success() { echo -e "${GREEN}[OK]${NC} $1"; }
warn() { echo -e "${YELLOW}[WARN]${NC} $1"; }

echo "==========================================="
echo "  Phase 4: Setup Argo CD"
echo "==========================================="

# Create namespace
info "Creating namespace '${ARGOCD_NAMESPACE}'..."
kubectl create namespace "${ARGOCD_NAMESPACE}" --dry-run=client -o yaml | kubectl apply -f -
success "Namespace '${ARGOCD_NAMESPACE}' ready"

# Install Argo CD
info "Installing Argo CD..."
kubectl apply -n argocd \
  --server-side \
  --force-conflicts \
  -f https://raw.githubusercontent.com/argoproj/argo-cd/stable/manifests/install.yaml
success "Argo CD manifests applied"

# Wait for all deployments to be ready
info "Waiting for Argo CD pods to be ready (this may take 2-3 minutes)..."
kubectl wait --for=condition=Available deployment --all \
  -n "${ARGOCD_NAMESPACE}" --timeout=300s
success "All Argo CD pods are ready"

# Patch argocd-server to disable TLS (for lab port-forward simplicity)
info "Patching argocd-server for insecure mode (lab only)..."
kubectl patch deployment argocd-server -n "${ARGOCD_NAMESPACE}" \
  --type='json' \
  -p='[{"op": "add", "path": "/spec/template/spec/containers/0/command/-", "value": "--insecure"}]' \
  2>/dev/null || warn "Patch may already be applied"

# Wait for rollout
kubectl rollout status deployment/argocd-server -n "${ARGOCD_NAMESPACE}" --timeout=120s

# Get initial admin password
info "Retrieving Argo CD admin password..."
ARGOCD_PASSWORD=$(kubectl -n "${ARGOCD_NAMESPACE}" get secret argocd-initial-admin-secret \
  -o jsonpath='{.data.password}' | base64 -d)

echo ""
success "Argo CD setup complete!"
echo "  Namespace: ${ARGOCD_NAMESPACE}"
echo "  Username:  admin"
echo "  Password:  ${ARGOCD_PASSWORD}"
echo ""
echo "  To access the UI, run:"
echo "  kubectl port-forward svc/argocd-server -n ${ARGOCD_NAMESPACE} ${ARGOCD_PORT}:80 &"
echo "  Then open: http://localhost:${ARGOCD_PORT}"
echo ""
warn "⚠️  Production should use proper TLS and disable insecure mode."
warn "⚠️  Production should use manual sync with approval workflows."
