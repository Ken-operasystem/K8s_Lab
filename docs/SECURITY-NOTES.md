# 🛡️ Security Notes — Secure GitOps Kubernetes Lab

This document distinguishes between what's acceptable in a **local learning lab** and what's required for **production environments**. Read this carefully before deploying any lab patterns to production.

---

## Table of Contents

- [What's OK for the Lab](#whats-ok-for-the-lab)
- [What's NOT OK for Production](#whats-not-ok-for-production)
- [Production Upgrade Checklist](#production-upgrade-checklist)
- [InfisicalSecret CRD Versioning](#infisicalsecret-crd-versioning)

---

## What's OK for the Lab

The following shortcuts are used in this lab to simplify setup and reduce friction for learning. **These are intentionally insecure and exist only to keep the lab accessible.**

| Practice | Why It's OK Here | Lab Example |
| -------- | ---------------- | ----------- |
| **HTTP (no TLS)** | Everything runs on localhost — no network exposure | Harbor on `http://localhost:8082` |
| **`start-dev` mode** | Keycloak dev mode uses H2 in-memory DB, no HTTPS | `args: ["start-dev"]` |
| **Auto-sync enabled** | Argo CD auto-sync deploys immediately without approval | `automated: { prune: true, selfHeal: true }` |
| **Default passwords** | Memorable defaults for quick setup | Harbor: `Harbor12345`, Keycloak: `admin/admin` |
| **Docker socket mount** | Jenkins needs Docker access for image builds | `-v /var/run/docker.sock:/var/run/docker.sock` |
| **Insecure registries** | k3d pulls from Harbor over HTTP | `registries.yaml` with HTTP endpoint |
| **Temp secrets in YAML** | Credentials stored as plain text in manifests | `password: YOUR_TOKEN` in Secret YAML |
| **Admin API exposed** | APISIX Admin API accessible from within cluster | `allow.ipList: [0.0.0.0/0]` |
| **Single replicas** | All components run single instances | `replicas: 1` everywhere |
| **No network policies** | All pods can communicate freely | No `NetworkPolicy` resources |
| **No resource quotas** | No CPU/memory limits enforced | No `ResourceQuota` or `LimitRange` |

> **⚠️ Warning:** Every item in this table represents a **security vulnerability** in a production environment. Do not copy lab configurations into production without applying the hardening steps below.

---

## What's NOT OK for Production

### 🔒 TLS / HTTPS Everywhere

**Harbor must use HTTPS with valid certificates.**

```yaml
# harbor.yml — Production configuration
hostname: harbor.yourdomain.com
https:
  port: 443
  certificate: /etc/harbor/certs/harbor.crt
  private_key: /etc/harbor/certs/harbor.key
```

- Use certificates from a trusted CA (Let's Encrypt, internal PKI)
- Enable **TLS on all internal communication** between Harbor components
- Configure container runtimes to require HTTPS for all registries
- Never use `insecure-registries` in production Docker configurations

---

### 🔒 Keycloak Must NOT Use `start-dev`

**Use production mode with a proper database and HTTPS.**

```yaml
# Production Keycloak deployment
containers:
  - name: keycloak
    image: quay.io/keycloak/keycloak:24.0
    args:
      - "start"                          # NOT start-dev
      - "--db=postgres"
      - "--db-url=jdbc:postgresql://postgres:5432/keycloak"
      - "--hostname=keycloak.yourdomain.com"
      - "--https-certificate-file=/certs/tls.crt"
      - "--https-certificate-key-file=/certs/tls.key"
    env:
      - name: KC_DB_USERNAME
        valueFrom:
          secretKeyRef:
            name: keycloak-db-creds
            key: username
      - name: KC_DB_PASSWORD
        valueFrom:
          secretKeyRef:
            name: keycloak-db-creds
            key: password
```

What changes in production:
- Use `start` instead of `start-dev`
- Use PostgreSQL (or MySQL) instead of embedded H2
- Enable HTTPS with valid certificates
- Set strong admin credentials via Kubernetes Secrets (not env vars)
- Enable brute-force protection and account lockout policies

---

### 🔒 Argo CD Should Use Manual Sync with Approval

**Disable auto-sync; require human review before deployments.**

```yaml
# Production Argo CD Application
spec:
  syncPolicy:
    # Remove 'automated' section entirely
    syncOptions:
      - CreateNamespace=false       # Don't auto-create namespaces
      - PrunePropagationPolicy=foreground
      - PruneLast=true
```

Additional production settings:
- Enable **sync windows** to restrict when deployments can happen
- Configure **RBAC policies** to control who can sync which apps
- Enable **SSO integration** (Keycloak, Okta, etc.) for the Argo CD UI
- Set up **notifications** for sync events (Slack, PagerDuty)
- Use **App of Apps** pattern for multi-environment management
- Require **PR-based GitOps** — changes to the GitOps repo must go through code review

---

### 🔒 APISIX Admin API Must Not Be Public

**Restrict the Admin API to internal access only.**

```yaml
# apisix-values.yaml — Production
admin:
  enabled: true
  type: ClusterIP              # Never NodePort or LoadBalancer
  allow:
    ipList:
      - 127.0.0.1/32           # Only localhost
      - 10.42.0.0/16           # Only cluster-internal CIDR
  credentials:
    admin: "CHANGE-THIS-STRONG-API-KEY"
    viewer: "CHANGE-THIS-VIEWER-KEY"
```

- Change the default Admin API key (`edd1c9f034335f136f87ad84b625c8f1`)
- Use mutual TLS (mTLS) for Admin API access
- Consider disabling the Admin API entirely and managing routes only via CRDs

---

### 🔒 APISIX Dashboard Must Not Be Public

**If the Dashboard is enabled, restrict access strictly.**

```yaml
# Production: disable dashboard entirely
dashboard:
  enabled: false
```

If Dashboard is required for operations:
- Place it behind a VPN or bastion host
- Enable authentication (LDAP, OIDC)
- Restrict to specific IP ranges
- Use HTTPS only

---

### 🔒 Kubernetes Secrets Are Base64, NOT Encrypted

**Base64 is encoding, not encryption. Anyone with API access can read Secrets.**

```bash
# This is NOT secure — anyone with 'get secrets' permission can decode:
kubectl get secret my-secret -o jsonpath='{.data.password}' | base64 -d
```

**Mitigation strategies:**

1. **Use Infisical / HashiCorp Vault** for actual secret management
2. **Enable etcd encryption at rest:**
   ```yaml
   # EncryptionConfiguration for the API server
   apiVersion: apiserver.config.k8s.io/v1
   kind: EncryptionConfiguration
   resources:
     - resources:
         - secrets
       providers:
         - aescbc:
             keys:
               - name: key1
                 secret: <base64-encoded-32-byte-key>
         - identity: {}
   ```
3. **Use RBAC** to restrict who can `get`, `list`, or `watch` Secrets
4. **Use Sealed Secrets** or **SOPS** for encrypting secrets in Git

---

### 🔒 Never Commit Sensitive Data to Git

**The following must NEVER be committed to version control:**

| File / Data Type | Example | Mitigation |
| ---------------- | ------- | ---------- |
| `.env` files | `DB_PASSWORD=secret123` | Add to `.gitignore` |
| API tokens | `glpat-xxxxxxxxxxxx` | Use CI/CD variables or Infisical |
| Passwords | `Harbor12345` | Use secret management tools |
| Private keys | `id_rsa`, `*.pem` | Store in secure vaults |
| `kubeconfig` files | `~/.kube/config` | Never share; use OIDC-based auth |
| TLS certificates | `tls.key`, `ca.key` | Store in cert-manager or vault |

**Recommended `.gitignore` additions:**
```gitignore
# Secrets and credentials
.env
.env.*
*.pem
*.key
**/secrets/
kubeconfig*

# Harbor
harbor/harbor.yml    # Contains passwords

# IDE
.vscode/
.idea/

# OS
.DS_Store
Thumbs.db
```

---

### 🔒 Use RBAC and Least-Privilege

**Every service account and user should have only the minimum permissions needed.**

```yaml
# Example: Read-only Role for a monitoring service
apiVersion: rbac.authorization.k8s.io/v1
kind: Role
metadata:
  name: monitoring-reader
  namespace: secure-lab
rules:
  - apiGroups: [""]
    resources: ["pods", "services", "endpoints"]
    verbs: ["get", "list", "watch"]     # No create, update, delete
  - apiGroups: [""]
    resources: ["secrets"]
    verbs: []                            # No access to secrets!
```

Production RBAC best practices:
- Avoid `cluster-admin` for any workload service account
- Use `Role` (namespace-scoped) instead of `ClusterRole` when possible
- Audit RBAC permissions regularly with tools like `kubectl-who-can` or `rbac-lookup`
- Disable auto-mounting of service account tokens:
  ```yaml
  automountServiceAccountToken: false
  ```

---

### 🔒 Enable Network Policies

**Restrict pod-to-pod communication to only what's necessary.**

```yaml
# Example: Only allow APISIX to reach the application
apiVersion: networking.k8s.io/v1
kind: NetworkPolicy
metadata:
  name: allow-apisix-only
  namespace: secure-lab
spec:
  podSelector:
    matchLabels:
      app: secure-lab-app
  policyTypes:
    - Ingress
  ingress:
    - from:
        - namespaceSelector:
            matchLabels:
              kubernetes.io/metadata.name: apisix
          podSelector:
            matchLabels:
              app.kubernetes.io/name: apisix
      ports:
        - port: 80
          protocol: TCP
```

```yaml
# Default deny all traffic in a namespace
apiVersion: networking.k8s.io/v1
kind: NetworkPolicy
metadata:
  name: default-deny-all
  namespace: secure-lab
spec:
  podSelector: {}
  policyTypes:
    - Ingress
    - Egress
```

> **📖 Note:** k3d uses Flannel by default, which does **not** enforce NetworkPolicies. For testing network policies locally, use k3d with Calico or Cilium CNI.

---

### 🔒 Use Pod Security Standards

**Enforce security contexts to prevent privilege escalation.**

```yaml
# Example: Restricted pod security context
spec:
  template:
    spec:
      securityContext:
        runAsNonRoot: true
        runAsUser: 1000
        runAsGroup: 1000
        fsGroup: 1000
        seccompProfile:
          type: RuntimeDefault
      containers:
        - name: app
          securityContext:
            allowPrivilegeEscalation: false
            readOnlyRootFilesystem: true
            capabilities:
              drop:
                - ALL
```

Enable **Pod Security Admission** at the namespace level:
```bash
kubectl label namespace secure-lab \
  pod-security.kubernetes.io/enforce=restricted \
  pod-security.kubernetes.io/warn=restricted \
  pod-security.kubernetes.io/audit=restricted
```

---

### 🔒 Rotate Credentials Regularly

**All credentials should have expiration dates and be rotated on a schedule.**

| Credential Type | Rotation Frequency | How |
| --------------- | ------------------ | --- |
| Harbor robot accounts | Every 90 days | Recreate via API, update Jenkins cred |
| GitLab tokens | Every 90 days | Generate new PAT, update all references |
| Keycloak client secrets | Every 90 days | Regenerate in client settings |
| Infisical machine identities | Every 180 days | Rotate via Infisical dashboard |
| Argo CD admin password | After initial setup | `argocd account update-password` |
| TLS certificates | Before expiry | Use cert-manager for auto-renewal |

---

### 🔒 Use Image Signing (Cosign / Notary)

**Verify that container images haven't been tampered with.**

```bash
# Sign an image with Cosign
cosign sign --key cosign.key YOUR_HARBOR_HOST:8082/secure-lab/app:v1

# Verify the signature
cosign verify --key cosign.pub YOUR_HARBOR_HOST:8082/secure-lab/app:v1
```

Production recommendations:
- Enable **Content Trust** in Harbor (Notary integration)
- Configure admission controllers (e.g., Kyverno, OPA Gatekeeper) to **reject unsigned images**
- Store signing keys in a KMS (AWS KMS, GCP KMS, Azure Key Vault)

---

### 🔒 Enable Audit Logging

**Track who did what, when, and from where.**

```yaml
# Kubernetes Audit Policy
apiVersion: audit.k8s.io/v1
kind: Policy
rules:
  - level: RequestResponse
    resources:
      - group: ""
        resources: ["secrets", "configmaps"]
  - level: Metadata
    resources:
      - group: ""
        resources: ["pods", "services"]
  - level: None
    resources:
      - group: ""
        resources: ["endpoints", "events"]
```

Enable audit logging for:
- Kubernetes API server
- Argo CD (who synced what, when)
- Harbor (who pushed/pulled which images)
- Keycloak (login attempts, admin actions)
- APISIX (access logs, Admin API changes)

---

## Production Upgrade Checklist

A component-by-component guide for hardening the lab into a production deployment.

### Harbor

| Item | Lab | Production |
| ---- | --- | ---------- |
| Protocol | HTTP | HTTPS with valid CA cert |
| Admin password | `Harbor12345` | Strong, rotated, stored in vault |
| Database | Embedded PostgreSQL | External HA PostgreSQL |
| Storage | Local filesystem | S3-compatible object storage |
| Vulnerability scanning | Optional (Trivy) | **Mandatory** — block critical CVEs |
| Replication | None | Cross-region replication |
| Garbage collection | Manual | Scheduled (cron) |
| Robot account scope | Broad project access | Per-repository, minimal permissions |

### Jenkins

| Item | Lab | Production |
| ---- | --- | ---------- |
| Docker access | Socket mount | Use Kaniko or Docker-in-Docker with TLS |
| Agent model | Built-in node | Dynamic Kubernetes agents (ephemeral pods) |
| Authentication | Admin user | LDAP/OIDC (Keycloak) integration |
| Plugin updates | Manual | Automated with security scanning |
| Backup | None | Scheduled backup of `JENKINS_HOME` |
| Network | Open | Behind VPN / private network |
| Secrets | Jenkins credentials store | External vault (Infisical, HashiCorp Vault) |

### Argo CD

| Item | Lab | Production |
| ---- | --- | ---------- |
| Sync policy | Auto-sync | Manual with approval workflows |
| Authentication | Admin password | SSO via Keycloak/Okta |
| RBAC | Default (full access) | Fine-grained per-team RBAC |
| TLS | Self-signed | Valid CA cert |
| HA mode | Single instance | HA with multiple replicas |
| Repository access | HTTPS with token | SSH with deploy keys or OIDC |
| Notifications | None | Slack, PagerDuty, email |
| Diff strategy | Default | Server-side diff for accuracy |

### APISIX

| Item | Lab | Production |
| ---- | --- | ---------- |
| Admin API | Exposed with default key | Disabled or mTLS-protected |
| Dashboard | Disabled | Behind VPN if needed |
| Rate limiting | None | Per-route / per-consumer limits |
| Authentication | None | JWT, OIDC, or API key per route |
| etcd | Single node | 3-node etcd cluster |
| TLS termination | None | At gateway level |
| WAF | None | Enable with security plugins |
| Logging | Default | Structured logging to centralized system |

### Infisical

| Item | Lab | Production |
| ---- | --- | ---------- |
| Host | SaaS (app.infisical.com) | Self-hosted or dedicated SaaS |
| Auth method | Universal Auth | OIDC or AWS/GCP/Azure native auth |
| Sync interval | 60 seconds | 10-30 seconds for critical secrets |
| Secret versioning | Not tracked | Enable versioning and audit trail |
| Access control | Single identity | Per-service machine identities |
| Backup | None | Regular project export / backup |

### Keycloak

| Item | Lab | Production |
| ---- | --- | ---------- |
| Mode | `start-dev` | `start` with full configuration |
| Database | Embedded H2 | External HA PostgreSQL |
| Protocol | HTTP | HTTPS only |
| Admin credentials | `admin/admin` | Strong, stored in vault, rotated |
| Clustering | Single instance | Multi-node with Infinispan cache |
| Theme | Default | Custom branded theme |
| Brute-force protection | Disabled | Enabled with lockout policy |
| Session management | Default | Short-lived sessions, refresh token rotation |
| Password policy | None | Complexity, history, expiration |

---

## InfisicalSecret CRD Versioning

> **⚠️ Warning:** The InfisicalSecret CRD schema is **not guaranteed to be stable** across operator versions. Breaking changes can occur between minor releases.

### Key Points

1. **Always check the API version** in the CRD definition:
   ```bash
   kubectl get crd infisicalsecrets.secrets.infisical.com -o jsonpath='{.spec.versions[*].name}'
   ```

2. **Schema may change** — fields can be renamed, restructured, or removed:
   ```yaml
   # v1alpha1 example — may differ in your version
   apiVersion: secrets.infisical.com/v1alpha1
   kind: InfisicalSecret
   ```

3. **Before upgrading the operator**, always:
   - Read the [Infisical changelog](https://infisical.com/changelog)
   - Back up existing InfisicalSecret resources:
     ```bash
     kubectl get infisicalsecret -A -o yaml > infisical-secrets-backup.yaml
     ```
   - Test the upgrade in a non-production environment first

4. **After upgrading**, verify all secrets are still syncing:
   ```bash
   kubectl get infisicalsecret -A
   # Check STATUS column — all should show Healthy/Synced
   ```

5. **Official documentation** is the source of truth:
   - [Infisical Kubernetes Operator Docs](https://infisical.com/docs/integrations/platforms/kubernetes)
   - [Infisical Helm Chart](https://github.com/Infisical/infisical/tree/main/helm-charts)

### Migration Example

If upgrading from operator v0.5.x to v0.7.x (hypothetical):

```yaml
# Old format (v0.5.x)
spec:
  authentication:
    serviceToken:
      serviceTokenSecretReference:
        secretName: infisical-token
        secretNamespace: secure-lab

# New format (v0.7.x) — Universal Auth replaces service tokens
spec:
  authentication:
    universalAuth:
      credentialsRef:
        secretName: infisical-machine-identity
        secretNamespace: secure-lab
      secretsScope:
        projectSlug: secure-lab
        envSlug: dev
        secretsPath: /
```

> **💡 Tip:** Infisical deprecated Service Tokens in favor of Machine Identities. Always use the latest authentication method recommended in the official documentation.

---

## Quick Reference: Security Command Cheat Sheet

```bash
# ---- Audit Current State ----
# Check for pods running as root
kubectl get pods -A -o jsonpath='{range .items[*]}{.metadata.namespace}/{.metadata.name}: runAsNonRoot={.spec.containers[0].securityContext.runAsNonRoot}{"\n"}{end}'

# List all secrets (check for unencrypted sensitive data)
kubectl get secrets -A --field-selector type!=kubernetes.io/service-account-token

# Check RBAC bindings
kubectl get clusterrolebindings -o custom-columns=NAME:.metadata.name,ROLE:.roleRef.name,SUBJECTS:.subjects[*].name

# Check network policies
kubectl get networkpolicies -A

# Check pod security admission labels
kubectl get namespaces --show-labels | grep pod-security

# ---- Scan for Common Issues ----
# Check for containers with privilege escalation
kubectl get pods -A -o json | jq '.items[] | select(.spec.containers[].securityContext.allowPrivilegeEscalation == true) | .metadata.namespace + "/" + .metadata.name'

# Check for containers running as root (UID 0)
kubectl get pods -A -o json | jq '.items[] | select(.spec.containers[].securityContext.runAsUser == 0) | .metadata.namespace + "/" + .metadata.name'

# Check for default service account usage
kubectl get pods -A -o json | jq '.items[] | select(.spec.serviceAccountName == "default") | .metadata.namespace + "/" + .metadata.name'
```

---

> **📚 Related:**
> - [Lab Guide](LAB-GUIDE.md) — step-by-step setup instructions
> - [Troubleshooting](TROUBLESHOOTING.md) — debugging common issues
> - [Main README](../README.md) — project overview
