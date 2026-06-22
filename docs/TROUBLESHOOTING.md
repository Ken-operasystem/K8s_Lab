# 🔧 Troubleshooting Guide — Secure GitOps Kubernetes Lab

A comprehensive reference for diagnosing and fixing common issues across all lab components.

---

## Table of Contents

- [Docker Desktop & WSL2](#docker-desktop--wsl2)
- [k3d Cluster](#k3d-cluster)
- [Harbor](#harbor)
- [Jenkins](#jenkins)
- [Argo CD](#argo-cd)
- [APISIX](#apisix)
- [Infisical](#infisical)
- [Keycloak](#keycloak)
- [General Issues](#general-issues)
- [Debug Commands Reference](#debug-commands-reference)
- [How to Collect Logs](#how-to-collect-logs)
- [How to Reset the Entire Lab](#how-to-reset-the-entire-lab)

---

## Docker Desktop & WSL2

### Docker Desktop Not Running

**Symptom:**
```
Cannot connect to the Docker daemon at unix:///var/run/docker.sock. Is the docker daemon running?
```

**Fix:**
1. Start Docker Desktop from the Windows Start Menu
2. Wait for the whale icon in the system tray to stop animating (fully started)
3. Verify:
   ```bash
   docker info
   ```

### WSL2 Not Enabled / Wrong Version

**Symptom:**
```
WSL 2 requires an update to its kernel component.
```
or `wsl --list --verbose` shows VERSION 1.

**Fix:**
```powershell
# Run in PowerShell as Administrator
wsl --update
wsl --set-default-version 2
wsl --set-version <DistroName> 2
```

### Docker Commands Fail Inside WSL2

**Symptom:**
```
permission denied while trying to connect to the Docker daemon socket
```

**Fix:**
```bash
# Add your user to the docker group
sudo usermod -aG docker $USER
# Log out and back in, or:
newgrp docker
```

If using Docker Desktop's WSL integration:
1. Open Docker Desktop → Settings → Resources → WSL Integration
2. Enable integration with your WSL distro
3. Restart Docker Desktop

### WSL2 Running Out of Memory

**Symptom:** Containers get OOM-killed, system becomes unresponsive.

**Fix:** Create or edit `%USERPROFILE%\.wslconfig`:
```ini
[wsl2]
memory=12GB
processors=6
swap=4GB
```
Then restart WSL:
```powershell
wsl --shutdown
```

---

## k3d Cluster

### Cluster Creation Fails

**Symptom:**
```
FATA[0000] Failed to create cluster 'lab-cluster': failed to create server node
```

**Fix:**
```bash
# Check if a cluster with the same name already exists
k3d cluster list

# Delete the old cluster
k3d cluster delete lab-cluster

# Check Docker resources — need at least 4GB available
docker system df
docker system prune -f   # Clean up unused resources

# Try creating again
k3d cluster create lab-cluster --agents 2
```

### Cluster Created but kubectl Can't Connect

**Symptom:**
```
The connection to the server localhost:XXXXX was refused
```

**Fix:**
```bash
# Check the cluster is running
k3d cluster list
# Expected: STATUS = running

# If stopped, start it
k3d cluster start lab-cluster

# Merge kubeconfig
k3d kubeconfig merge lab-cluster --kubeconfig-switch-context

# Verify context
kubectl config current-context
# Expected: k3d-lab-cluster
```

### Port Already in Use

**Symptom:**
```
Error: failed to create cluster: port 9080 is already in use
```

**Fix:**
```bash
# Find what's using the port
# In WSL:
sudo lsof -i :9080
# Or in PowerShell:
netstat -ano | findstr :9080

# Kill the conflicting process, or use a different port:
k3d cluster create lab-cluster --port "9081:80@loadbalancer"
```

### Nodes Not Ready

**Symptom:** `kubectl get nodes` shows `NotReady` status.

**Fix:**
```bash
# Check node conditions
kubectl describe node <node-name> | grep -A5 Conditions

# Check system pods
kubectl get pods -n kube-system

# Common cause: insufficient resources — free up Docker resources
docker system prune -f
```

---

## Harbor

### Harbor Containers Won't Start

**Symptom:** `docker compose up` fails, or containers restart in a loop.

**Fix:**
```bash
# Check logs for the failing container
cd harbor
docker compose logs core
docker compose logs db
docker compose logs nginx

# Common fix: data directory permissions
sudo chown -R 10000:10000 /data/harbor

# If port 8082 is taken:
docker compose down
# Edit harbor.yml to use a different port, then:
sudo ./install.sh
```

### Can't Push Images to Harbor

**Symptom:**
```
Error response from daemon: Get "https://YOUR_HARBOR_HOST:8082/v2/": http: server gave HTTP response to HTTPS client
```

**Fix:** Docker tries HTTPS by default. For HTTP registries, configure Docker:

```bash
# Option 1: Add insecure registry to Docker daemon
# Edit /etc/docker/daemon.json (or Docker Desktop settings):
{
  "insecure-registries": ["YOUR_HARBOR_HOST:8082"]
}

# Restart Docker
sudo systemctl restart docker
# Or restart Docker Desktop
```

> **💡 Tip:** In Docker Desktop: Settings → Docker Engine → add `"insecure-registries": ["YOUR_HARBOR_HOST:8082"]` to the JSON config.

### Harbor Login Fails

**Symptom:**
```
Error response from daemon: login attempt to http://localhost:8082/v2/ failed with status: 401
```

**Fix:**
```bash
# Verify credentials
curl -u "admin:Harbor12345" http://localhost:8082/api/v2.0/users/current

# If password was changed, reset it:
docker compose down
# Edit harbor.yml: harbor_admin_password: Harbor12345
sudo ./install.sh
```

### Insecure Registry Not Working with k3d

**Symptom:** k3d nodes can't pull from Harbor.

**Fix:**
```bash
# Verify the registries config is applied
docker exec k3d-lab-cluster-server-0 cat /etc/rancher/k3s/registries.yaml

# If missing, recreate cluster with the config:
k3d cluster delete lab-cluster
k3d cluster create lab-cluster \
  --registry-config /tmp/registries.yaml \
  --port "9080:80@loadbalancer" \
  --agents 2
```

---

## Jenkins

### Jenkins Can't Connect to Docker

**Symptom:**
```
Cannot connect to the Docker daemon at unix:///var/run/docker.sock
```

**Fix:**
```bash
# Ensure docker.sock is mounted
docker inspect jenkins | grep -A3 "Binds"
# Should show: "/var/run/docker.sock:/var/run/docker.sock"

# Fix permissions inside the Jenkins container
docker exec -u root jenkins chmod 666 /var/run/docker.sock

# If that doesn't work, install Docker CLI inside Jenkins:
docker exec -u root jenkins bash -c "
  apt-get update && apt-get install -y docker.io
"
```

### Credential Issues

**Symptom:** Pipeline fails with `Credentials not found` or `Authentication failed`.

**Fix:**
1. Go to **Manage Jenkins → Credentials**
2. Verify all four credentials exist: `harbor-host`, `harbor-robot`, `gitlab-ssh`, `gitops-repo-url`
3. Check credential IDs match exactly (case-sensitive)
4. For SSH keys: ensure the key format is correct (OpenSSH format)

```bash
# Test SSH key from inside Jenkins container
docker exec jenkins ssh -T git@gitlab.com -i /var/jenkins_home/.ssh/id_rsa
# ✅ Expected: "Welcome to GitLab, @username!"
```

### Pipeline Build Failures

**Symptom:** Build fails at various stages.

**Debug steps:**
```bash
# 1. Check Jenkins console output for the build
# Jenkins UI → Build → Console Output

# 2. Common: Docker build fails — missing Dockerfile
# Ensure Jenkinsfile path matches your repo structure

# 3. Common: Git clone fails
# Verify the GitLab URL and credentials

# 4. Common: Harbor push fails — check docker login
docker exec jenkins docker login YOUR_HARBOR_HOST:8082
```

### Jenkins Out of Memory

**Symptom:** Jenkins becomes unresponsive, browser shows "502 Bad Gateway".

**Fix:**
```bash
# Restart with more memory
docker stop jenkins
docker rm jenkins
docker run -d --name jenkins \
  -p 8081:8080 -p 50000:50000 \
  -v jenkins_home:/var/jenkins_home \
  -v /var/run/docker.sock:/var/run/docker.sock \
  -e JAVA_OPTS="-Xmx2048m -Xms512m" \
  jenkins/jenkins:lts
```

---

## Argo CD

### Sync Failures

**Symptom:** Application shows `SyncFailed` or `OutOfSync` status.

**Fix:**
```bash
# Check sync status and error message
argocd app get secure-lab-app

# Force a sync
argocd app sync secure-lab-app

# If stuck, try a hard refresh
argocd app get secure-lab-app --hard-refresh

# Check Argo CD application controller logs
kubectl logs -n argocd deploy/argocd-application-controller --tail=50
```

### Repository Not Accessible

**Symptom:**
```
rpc error: code = Unknown desc = error creating SSH agent: "SSH agent requested but SSH_AUTH_SOCK not-specified"
```
or
```
repository not found
```

**Fix:**
```bash
# Verify repo is added correctly
argocd repo list

# Re-add with correct credentials
argocd repo rm https://gitlab.com/YOUR_GROUP/gitops-repo.git
argocd repo add https://gitlab.com/YOUR_GROUP/gitops-repo.git \
  --username YOUR_GROUP \
  --password YOUR_TOKEN

# Check repo connectivity
argocd repo get https://gitlab.com/YOUR_GROUP/gitops-repo.git
```

### Image Pull Errors

**Symptom:** Pods stuck in `ImagePullBackOff` or `ErrImagePull`.

**Fix:**
```bash
# Check the exact error
kubectl describe pod -n secure-lab -l app=secure-lab-app | grep -A5 "Events"

# Common: Missing image pull secret
kubectl create secret docker-registry harbor-pull-secret \
  --namespace secure-lab \
  --docker-server=YOUR_HARBOR_HOST:8082 \
  --docker-username='robot$jenkins-push' \
  --docker-password='YOUR_SECRET'

# Add to the deployment spec:
# spec.template.spec.imagePullSecrets:
#   - name: harbor-pull-secret

# Common: Insecure registry not configured
# Ensure k3d was created with --registry-config
```

### Argo CD UI Not Loading

**Symptom:** `https://localhost:8083` doesn't respond.

**Fix:**
```bash
# Check port-forward is running
# If not, restart it:
kubectl port-forward svc/argocd-server -n argocd 8083:443

# Check Argo CD server pod
kubectl get pods -n argocd -l app.kubernetes.io/name=argocd-server
kubectl logs -n argocd deploy/argocd-server --tail=20
```

---

## APISIX

### Route Not Working

**Symptom:** `curl http://localhost:9080/app/` returns `404` or connection refused.

**Fix:**
```bash
# Check APISIX pods
kubectl get pods -n apisix

# Check APISIX logs
kubectl logs -n apisix -l app.kubernetes.io/name=apisix --tail=30

# Verify routes are registered
kubectl get apisixroute -A

# Check the APISIX ingress controller for errors
kubectl logs -n apisix deploy/apisix-ingress-controller --tail=30

# Ensure the backend service exists and has endpoints
kubectl get svc -n secure-lab
kubectl get endpoints -n secure-lab
```

### 502 Bad Gateway

**Symptom:** Route exists but APISIX returns `502 Bad Gateway`.

**Fix:**
```bash
# Backend service is unreachable — check:
# 1. Target service exists
kubectl get svc secure-lab-app -n secure-lab

# 2. Target pods are running and ready
kubectl get pods -n secure-lab -l app=secure-lab-app

# 3. Service port matches pod port
kubectl describe svc secure-lab-app -n secure-lab | grep -A3 "Port"
kubectl describe pod -n secure-lab -l app=secure-lab-app | grep "Container Port"

# 4. Cross-namespace routing: ensure ApisixRoute uses correct serviceName
# The serviceName must match the Kubernetes Service name in the target namespace

# 5. Test connectivity from APISIX pod to backend
kubectl exec -n apisix deploy/apisix -- curl -s http://secure-lab-app.secure-lab.svc:80/
```

### Plugin Configuration Issues

**Symptom:** APISIX plugin (e.g., `openid-connect`, `proxy-rewrite`) not working.

**Fix:**
```bash
# Check APISIX error logs
kubectl logs -n apisix deploy/apisix --tail=50 | grep "error"

# Verify plugin is enabled in APISIX config
kubectl exec -n apisix deploy/apisix -- cat /usr/local/apisix/conf/config.yaml \
  | grep -A10 "plugins:"

# Check the ApisixRoute CR for plugin config errors
kubectl describe apisixroute -n secure-lab secure-lab-route
```

### APISIX Admin API Issues

**Symptom:** Can't manage routes via Admin API.

**Fix:**
```bash
# Verify Admin API is accessible from within the cluster
kubectl exec -n apisix deploy/apisix -- \
  curl -s http://127.0.0.1:9180/apisix/admin/routes \
  -H "X-API-KEY: edd1c9f034335f136f87ad84b625c8f1"

# Check if the Admin API key was changed
kubectl exec -n apisix deploy/apisix -- \
  cat /usr/local/apisix/conf/config.yaml | grep "admin_key" -A5
```

---

## Infisical

### Operator Pod Crashes

**Symptom:** Infisical operator pod in `CrashLoopBackOff`.

**Fix:**
```bash
# Check operator logs
kubectl logs -n infisical deploy/infisical-secrets-operator --tail=50

# Common: CRD not installed
kubectl get crd | grep infisical
# If missing, reinstall:
helm uninstall infisical-operator -n infisical
helm install infisical-operator infisical/secrets-operator -n infisical

# Common: Wrong Helm chart version
helm search repo infisical --versions
```

### CRD Version Mismatch

**Symptom:**
```
error: the server doesn't have a resource type "InfisicalSecret"
```
or
```
no matches for kind "InfisicalSecret" in version "secrets.infisical.com/v1alpha1"
```

**Fix:**
```bash
# Check installed CRD version
kubectl get crd infisicalsecrets.secrets.infisical.com -o yaml | grep "version"

# The apiVersion in your YAML must match the installed CRD
# Check official docs for the correct apiVersion:
# https://infisical.com/docs/integrations/platforms/kubernetes

# Upgrade the operator to match your CRD YAML version
helm upgrade infisical-operator infisical/secrets-operator \
  --namespace infisical --version <correct-version>
```

### Secret Not Syncing

**Symptom:** InfisicalSecret created but target Kubernetes Secret doesn't appear.

**Fix:**
```bash
# Check InfisicalSecret status
kubectl get infisicalsecret -n secure-lab -o yaml

# Look for status conditions
kubectl describe infisicalsecret app-secrets -n secure-lab

# Common: Wrong credentials
kubectl get secret infisical-machine-identity -n secure-lab -o yaml
# Verify clientId and clientSecret are correct

# Common: Wrong project slug or environment slug
# Double-check these match your Infisical dashboard exactly:
#   projectSlug: secure-lab
#   envSlug: dev

# Common: Network issue — can't reach Infisical API
kubectl exec -n infisical deploy/infisical-secrets-operator -- \
  curl -s https://app.infisical.com/api/status
```

---

## Keycloak

### Realm Not Found

**Symptom:**
```
Realm does not exist
```
or OIDC discovery returns 404.

**Fix:**
```bash
# Verify the realm exists
curl -s http://localhost:8084/realms/secure-lab | jq .realm
# ✅ Expected: "secure-lab"

# If not, create it via the Admin Console:
# http://localhost:8084 → Create Realm → Name: secure-lab
```

### Redirect URI Mismatch

**Symptom:**
```
Invalid parameter: redirect_uri
```

**Fix:**
1. Go to Keycloak Admin → **secure-lab** realm → **Clients** → `secure-lab-app`
2. Check **Valid redirect URIs** — it must match your application's callback URL exactly
3. Use wildcards carefully: `http://localhost:9080/*` covers all paths

```bash
# Verify client settings via API
TOKEN=$(curl -s -X POST "http://localhost:8084/realms/master/protocol/openid-connect/token" \
  -d "username=admin&password=admin&grant_type=password&client_id=admin-cli" | jq -r '.access_token')

curl -s "http://localhost:8084/admin/realms/secure-lab/clients?clientId=secure-lab-app" \
  -H "Authorization: Bearer ${TOKEN}" | jq '.[0].redirectUris'
```

### OIDC Token Request Fails

**Symptom:**
```
{"error":"unauthorized_client","error_description":"Invalid client or Invalid client credentials"}
```

**Fix:**
```bash
# Verify client authentication is enabled (confidential client)
# Check that client_secret is correct

# Test with correct credentials:
curl -s -X POST "http://localhost:8084/realms/secure-lab/protocol/openid-connect/token" \
  -d "grant_type=password" \
  -d "client_id=secure-lab-app" \
  -d "client_secret=YOUR_KEYCLOAK_CLIENT_SECRET" \
  -d "username=testuser" \
  -d "password=testpassword" | jq .

# Common: client_id or client_secret doesn't match
# Common: User doesn't exist in the 'secure-lab' realm (check the correct realm!)
```

### Keycloak Pod Won't Start

**Symptom:** Keycloak pod stuck in `CrashLoopBackOff` or `Pending`.

**Fix:**
```bash
# Check pod events
kubectl describe pod -n keycloak -l app=keycloak

# Check logs
kubectl logs -n keycloak -l app=keycloak --tail=50

# Common: Insufficient memory (Keycloak needs at least 512MB)
# Add resource requests to the deployment:
# resources:
#   requests:
#     memory: "512Mi"
#     cpu: "500m"
#   limits:
#     memory: "1Gi"
#     cpu: "1000m"
```

---

## General Issues

### DNS Resolution Issues in WSL2

**Symptom:** `curl` or `git` commands fail with DNS resolution errors inside WSL2.

**Fix:**
```bash
# Option 1: Manually set DNS
sudo bash -c 'echo "nameserver 8.8.8.8" > /etc/resolv.conf'

# Option 2: Prevent WSL from auto-generating resolv.conf
sudo bash -c 'cat > /etc/wsl.conf << EOF
[network]
generateResolvConf = false
EOF'
sudo bash -c 'echo "nameserver 8.8.8.8" > /etc/resolv.conf'
# Restart WSL from PowerShell: wsl --shutdown
```

### Port Conflicts

**Symptom:** Service can't bind to its designated port.

**Reference of ports used by this lab:**

| Port  | Service    |
| ----- | ---------- |
| 8081  | Jenkins    |
| 8082  | Harbor     |
| 8083  | Argo CD    |
| 8084  | Keycloak   |
| 9080  | APISIX     |
| 50000 | Jenkins Agent |

**Fix:**
```bash
# Find what's using a port (WSL/Linux)
sudo lsof -i :<PORT>
sudo kill <PID>

# Find what's using a port (PowerShell)
Get-Process -Id (Get-NetTCPConnection -LocalPort <PORT>).OwningProcess
```

### Resource Constraints (Pods Pending/OOMKilled)

**Symptom:** Pods in `Pending` state with `Insufficient cpu` or `Insufficient memory`.

**Fix:**
```bash
# Check node resource usage
kubectl top nodes
kubectl top pods -A

# Check why pods are pending
kubectl describe pod <pod-name> -n <namespace> | grep -A5 "Events"

# Option 1: Increase Docker Desktop resources
# Settings → Resources → increase Memory/CPU

# Option 2: Reduce replicas for lab components
# Edit deployments to use replicas: 1

# Option 3: Remove resource limits from lab deployments
kubectl patch deployment <name> -n <ns> --type json \
  -p '[{"op":"remove","path":"/spec/template/spec/containers/0/resources/limits"}]'
```

### kubectl Context Wrong

**Symptom:** Commands affect the wrong cluster.

**Fix:**
```bash
# List all contexts
kubectl config get-contexts

# Switch to the lab cluster
kubectl config use-context k3d-lab-cluster

# Verify
kubectl cluster-info
```

---

## Debug Commands Reference

### Universal Debug Commands

```bash
# ---- Pod Diagnostics ----
# Get all pods across all namespaces
kubectl get pods -A

# Get pods with extra info (node, IP)
kubectl get pods -n <namespace> -o wide

# Describe a pod (events, conditions, volumes)
kubectl describe pod <pod-name> -n <namespace>

# Get pod logs (current instance)
kubectl logs <pod-name> -n <namespace> --tail=100

# Get pod logs (previous crashed instance)
kubectl logs <pod-name> -n <namespace> --previous

# Follow logs in real-time
kubectl logs -f <pod-name> -n <namespace>

# Multi-container pod — specify container
kubectl logs <pod-name> -n <namespace> -c <container-name>

# ---- Service & Networking ----
# List services
kubectl get svc -n <namespace>

# Check endpoints (are pods registered?)
kubectl get endpoints -n <namespace>

# DNS test from inside a pod
kubectl run -it --rm debug --image=busybox --restart=Never -- \
  nslookup <service-name>.<namespace>.svc.cluster.local

# ---- Resource Usage ----
kubectl top nodes
kubectl top pods -n <namespace>

# ---- Events ----
# Cluster-wide events (sorted by time)
kubectl get events -A --sort-by='.lastTimestamp' | tail -20

# Namespace-specific events
kubectl get events -n <namespace> --sort-by='.lastTimestamp'
```

### Component-Specific Debug

```bash
# ---- Harbor ----
docker compose -f /path/to/harbor/docker-compose.yml logs --tail=50
curl -s -u admin:Harbor12345 http://localhost:8082/api/v2.0/health | jq .

# ---- Jenkins ----
docker logs jenkins --tail=50
curl -s http://localhost:8081/api/json | jq .

# ---- Argo CD ----
argocd app list
argocd app get secure-lab-app --show-operation
kubectl logs -n argocd deploy/argocd-application-controller --tail=50
kubectl logs -n argocd deploy/argocd-repo-server --tail=50

# ---- APISIX ----
kubectl logs -n apisix deploy/apisix --tail=50
kubectl logs -n apisix deploy/apisix-ingress-controller --tail=50
kubectl get apisixroute -A -o yaml

# ---- Infisical ----
kubectl logs -n infisical deploy/infisical-secrets-operator --tail=50
kubectl get infisicalsecret -A -o yaml

# ---- Keycloak ----
kubectl logs -n keycloak -l app=keycloak --tail=50
curl -s http://localhost:8084/realms/secure-lab/.well-known/openid-configuration | jq .issuer
```

---

## How to Collect Logs

When reporting an issue or debugging systematically, collect logs from all components:

```bash
#!/bin/bash
# collect-logs.sh — Run from WSL2

LOGDIR="./lab-debug-logs-$(date +%Y%m%d-%H%M%S)"
mkdir -p "$LOGDIR"

echo "Collecting cluster info..."
kubectl cluster-info dump > "$LOGDIR/cluster-info.txt" 2>&1

echo "Collecting pod statuses..."
kubectl get pods -A -o wide > "$LOGDIR/all-pods.txt" 2>&1

echo "Collecting events..."
kubectl get events -A --sort-by='.lastTimestamp' > "$LOGDIR/events.txt" 2>&1

echo "Collecting node info..."
kubectl describe nodes > "$LOGDIR/nodes.txt" 2>&1

# Namespace-specific logs
for NS in argocd apisix infisical keycloak secure-lab; do
  echo "Collecting logs for namespace: $NS"
  mkdir -p "$LOGDIR/$NS"
  for POD in $(kubectl get pods -n $NS -o jsonpath='{.items[*].metadata.name}'); do
    kubectl logs "$POD" -n "$NS" --tail=200 > "$LOGDIR/$NS/$POD.log" 2>&1
    kubectl describe pod "$POD" -n "$NS" > "$LOGDIR/$NS/$POD-describe.txt" 2>&1
  done
done

# Jenkins & Harbor (Docker containers)
echo "Collecting Jenkins logs..."
docker logs jenkins > "$LOGDIR/jenkins.log" 2>&1

echo "Collecting Harbor logs..."
docker compose -f /path/to/harbor/docker-compose.yml logs > "$LOGDIR/harbor.log" 2>&1

echo "Done! Logs saved to $LOGDIR"
tar czf "$LOGDIR.tar.gz" "$LOGDIR"
echo "Compressed: $LOGDIR.tar.gz"
```

---

## How to Reset the Entire Lab

When everything is broken beyond repair, perform a full reset:

### Option 1: Soft Reset (Keep Docker images)

```bash
# Delete the k3d cluster
k3d cluster delete lab-cluster

# Stop and remove Jenkins
docker stop jenkins && docker rm jenkins

# Stop Harbor
cd /path/to/harbor && docker compose down

# Remove persistent volumes (optional)
docker volume rm jenkins_home

# Recreate everything from Phase 1
k3d cluster create lab-cluster \
  --port "9080:80@loadbalancer" \
  --port "9443:443@loadbalancer" \
  --agents 2 \
  --k3s-arg "--disable=traefik@server:0"
```

### Option 2: Hard Reset (Clean slate)

```bash
# Delete everything
k3d cluster delete lab-cluster
docker stop jenkins && docker rm jenkins
cd /path/to/harbor && docker compose down -v
docker volume rm jenkins_home

# Nuclear option: remove ALL Docker resources
docker system prune -a --volumes -f

# Warning: This removes ALL Docker images, containers, networks, and volumes!
# You will need to re-download everything.

# Recreate from Phase 1 of the Lab Guide
```

### Option 3: Reset a Single Component

```bash
# Reset just Argo CD
kubectl delete -n argocd -f https://raw.githubusercontent.com/argoproj/argo-cd/stable/manifests/install.yaml
kubectl apply -n argocd -f https://raw.githubusercontent.com/argoproj/argo-cd/stable/manifests/install.yaml

# Reset just APISIX
helm uninstall apisix -n apisix
helm install apisix apisix/apisix -n apisix -f helm/apisix-values.yaml

# Reset just Infisical
helm uninstall infisical-operator -n infisical
kubectl delete infisicalsecret --all -n secure-lab
helm install infisical-operator infisical/secrets-operator -n infisical

# Reset just Keycloak
kubectl delete -f keycloak/ -n keycloak
kubectl apply -f keycloak/ -n keycloak

# Reset just the application
kubectl delete all -n secure-lab --all
# Then re-sync from Argo CD:
argocd app sync secure-lab-app
```

---

> **📚 Related:**
> - [Lab Guide](LAB-GUIDE.md) — step-by-step setup instructions
> - [Security Notes](SECURITY-NOTES.md) — security considerations
> - [Main README](../README.md) — project overview
