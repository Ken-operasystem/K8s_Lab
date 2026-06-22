#!/usr/bin/env bash
set -euo pipefail

# =============================================================================
# 06-setup-infisical.sh - Install Infisical Secrets Operator
# =============================================================================
# Installs the Infisical Secrets Operator via Helm.
# The operator watches for InfisicalSecret CRDs and syncs secrets
# from Infisical Cloud/self-hosted into Kubernetes Secrets.
# NOTE: InfisicalSecret CRD schema may change between operator versions.
# =============================================================================

INFISICAL_NAMESPACE="infisical"

# Colors
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m'

info() { echo -e "${BLUE}[INFO]${NC} $1"; }
success() { echo -e "${GREEN}[OK]${NC} $1"; }
warn() { echo -e "${YELLOW}[WARN]${NC} $1"; }

echo "==========================================="
echo "  Phase 6: Setup Infisical Operator"
echo "==========================================="

# Add Infisical Helm repo
info "Adding Infisical Helm repository..."
helm repo add infisical https://dl.cloudsmith.io/public/infisical/helm-charts/helm/charts/
helm repo update
success "Helm repo added"

# Create namespace
info "Creating namespace '${INFISICAL_NAMESPACE}'..."
kubectl create namespace "${INFISICAL_NAMESPACE}" --dry-run=client -o yaml | kubectl apply -f -
success "Namespace '${INFISICAL_NAMESPACE}' ready"

# Install Infisical Secrets Operator
info "Installing Infisical Secrets Operator via Helm..."
helm upgrade --install infisical-secrets-operator infisical/secrets-operator \
  --namespace "${INFISICAL_NAMESPACE}" \
  --wait \
  --timeout 120s
success "Infisical Operator installed"

# Wait for operator pod
info "Waiting for Infisical Operator pod to be ready..."
kubectl wait --for=condition=Ready pods --all \
  -n "${INFISICAL_NAMESPACE}" --timeout=120s
success "Infisical Operator is ready"

kubectl get pods -n "${INFISICAL_NAMESPACE}"

echo ""
success "Infisical Operator setup complete!"
echo ""
echo "  ╔══════════════════════════════════════════════════════════════════╗"
echo "  ║  NEXT STEPS (Manual):                                          ║"
echo "  ╠══════════════════════════════════════════════════════════════════╣"
echo "  ║  1. Create a project in Infisical (Cloud or self-hosted)        ║"
echo "  ║  2. Add secrets (e.g., APP_SECRET) in the 'prod' environment   ║"
echo "  ║  3. Create a Machine Identity with Universal Auth              ║"
echo "  ║  4. Create the token secret in Kubernetes:                     ║"
echo "  ║     kubectl create secret generic infisical-token \\            ║"
echo "  ║       --from-literal=clientId=YOUR_CLIENT_ID \\                 ║"
echo "  ║       --from-literal=clientSecret=YOUR_CLIENT_SECRET \\         ║"
echo "  ║       -n secure-lab                                            ║"
echo "  ║  5. Apply the InfisicalSecret CRD from the GitOps repo        ║"
echo "  ╚══════════════════════════════════════════════════════════════════╝"
echo ""
warn "⚠️  InfisicalSecret CRD schema may change between operator versions."
warn "    Always check: https://infisical.com/docs/integrations/platforms/kubernetes"
