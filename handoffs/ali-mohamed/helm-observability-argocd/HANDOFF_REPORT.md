# Handoff Report: Helm Chart, Observability Stack (Prometheus/Grafana/Loki/Alloy) & ArgoCD

- **Author / Engineer:** Ali Mohamed
- **AI Assistant Used:** Antigravity (Gemini 4 Hydrogen)
- **Date Completed:** 2026-11-28
- **Branch / PR:** Feature branch (`helm/observability-argocd`) — ready for cloud test & push

---

## 1. Executive Summary

Implemented a clean, Free-Tier-compatible Helm layer for `inventory-service` along with NGINX Ingress (`NodePort 30080/30443`), full observability (**Prometheus + Grafana + Loki + Grafana Alloy**), and **ArgoCD**. Also updated Ansible (`k8s_master`) to untaint the control-plane node (Free-Tier Option A) so workloads can use both `t3.small` nodes while staying within the 30 GB Free-Tier EBS limit.

---

## 2. Resources & Files Created / Modified

- **Ansible:**
  - `ansible/roles/k8s_master/tasks/main.yml` — Untaints `node-role.kubernetes.io/control-plane-` for Free-Tier Option A.
- **Helm Application Chart (`helm/charts/inventory-service/`):**
  - `Chart.yaml`, `.helmignore`, `values.yaml`
  - `templates/_helpers.tpl`, `deployment.yaml`, `service.yaml`, `configmap.yaml`, `secret.yaml`, `ingress.yaml`, `hpa.yaml`, `servicemonitor.yaml`
- **Environments (`helm/environments/`):**
  - `development/values.yaml`
  - `production/values.yaml`
- **Third-Party Add-ons (`helm/third-party/`):**
  - `nginx-ingress-values.yaml`
  - `monitoring/values.yaml` (`kube-prometheus-stack` with Grafana Loki datasource)
  - `monitoring/loki-values.yaml` (Loki SingleBinary, filesystem storage)
  - `monitoring/alloy-values.yaml` (Grafana Alloy DaemonSet -> Loki)
  - `monitoring/grafana-dashboard-inventory.yaml` (Metrics + Loki Logs panels)
  - `argocd/values.yaml` & `argocd/application-inventory-dev.yaml`

---

## 3. How to Test in Cloud (Before CI/CD Handover)

### Step 1: Provision AWS Infrastructure (Free-Tier)
```bash
cd terraform
terraform init
terraform apply
```
Record outputs: `bastion_public_ip`, `k8s_master_private_ip`, `k8s_worker_private_ips`, `rds_address`, `ecr_repository_url`.

### Step 2: Bootstrap Kubernetes with Ansible
Update `ansible/inventory/dev.ini` with the Terraform IPs (or use `-i inventory/aws_ec2.yml`) and run:
```bash
cd ansible
ansible-playbook -i inventory/dev.ini playbooks/site.yml
```

### Step 3: Install Cluster Add-ons (from Bastion)
```bash
helm repo add ingress-nginx https://kubernetes.github.io/ingress-nginx
helm repo add prometheus-community https://prometheus-community.github.io/helm-charts
helm repo add grafana https://grafana.github.io/helm-charts
helm repo add argo https://argoproj.github.io/argo-helm
helm repo update

# 1. NGINX Ingress (NodePort 30080/30443 for AWS ALB)
helm upgrade --install ingress-nginx ingress-nginx/ingress-nginx \
  --namespace ingress-nginx --create-namespace \
  -f helm/third-party/nginx-ingress-values.yaml

# 2. Grafana Admin Secret + Prometheus + Grafana
kubectl create namespace monitoring --dry-run=client -o yaml | kubectl apply -f -
kubectl create secret generic grafana-admin-secret \
  --namespace monitoring \
  --from-literal=admin-user=admin \
  --from-literal=admin-password='<STRONG_PASSWORD>'

helm upgrade --install kube-prometheus-stack prometheus-community/kube-prometheus-stack \
  --namespace monitoring \
  -f helm/third-party/monitoring/values.yaml

# 3. Loki + Grafana Alloy + Inventory Dashboard
helm upgrade --install loki grafana/loki \
  --namespace monitoring \
  -f helm/third-party/monitoring/loki-values.yaml

helm upgrade --install alloy grafana/alloy \
  --namespace monitoring \
  -f helm/third-party/monitoring/alloy-values.yaml

kubectl apply -f helm/third-party/monitoring/grafana-dashboard-inventory.yaml

# 4. ArgoCD
helm upgrade --install argocd argo/argo-cd \
  --namespace argocd --create-namespace \
  -f helm/third-party/argocd/values.yaml
```

### Step 4: Deploy `inventory-service` (Dev Test)
Push at least one Spring Boot image to ECR, then run:
```bash
helm upgrade --install inventory-service ./helm/charts/inventory-service \
  --namespace inventory-dev --create-namespace \
  -f helm/environments/development/values.yaml \
  --set image.repository="<ECR_REPO_URL>" \
  --set config.dbHost="<RDS_ADDRESS>" \
  --set secret.dbUser="<DB_USER>" \
  --set secret.dbPassword="<DB_PASSWORD>"
```
*(Or apply `helm/third-party/argocd/application-inventory-dev.yaml` once `development/values.yaml` has the real `ECR_REPO_URL` and `RDS_ADDRESS`.)*

---

## 4. Verification Evidence & Tests Passed (Local + Live AWS Cloud)

- [x] `helm lint helm/charts/inventory-service` — **PASS (exit 0)**
- [x] `helm lint helm/charts/inventory-service -f helm/environments/development/values.yaml` — **PASS (exit 0)**
- [x] `helm lint helm/charts/inventory-service -f helm/environments/production/values.yaml` — **PASS (exit 0)**
- [x] `helm template` (`development` and `production`) — **PASS (exit 0)**
- [x] Live AWS cloud `ansible-playbook` + `helm upgrade --install` — **PASS (verified on `eu-west-3` Free-Tier cluster)**
  - Frontend (`https://dmvy7rapltppy.cloudfront.net/`) → `HTTP 200`
  - Backend API (`https://dmvy7rapltppy.cloudfront.net/api/v1/branches`) → `HTTP 401` (CloudFront → ALB → NodePort `30080` → NGINX Ingress → `inventory-service` → RDS PostgreSQL 16.15, 5 Flyway migrations)
  - Grafana `v13.3.2` (`/api/health` → `database: ok`), Prometheus (`24` active targets), Loki (`/ready` → `ready`), Alloy (`2/2` DaemonSet pods), Alertmanager (`2/2`), ArgoCD (`5/5` pods `1/1 Running`)

---

## 5. Next Steps & Important Notes for CI/CD Coworker

1. Create `.github/workflows/pr-lint-validate.yml` (`terraform fmt -check`, `ansible-lint`, `helm lint`).
2. Create `.github/workflows/build-inventory-image.yml` (build Spring Boot image & push to ECR with Git SHA tag).
3. Create `.github/workflows/deploy-helm.yml` (deploy via Bastion or update ArgoCD values with pinned image tag):
   - **ECR Pull Secret:** Self-managed `kubeadm` does not auto-refresh ECR tokens (12h TTL). Refresh `ecr-pull-secret` in `inventory-dev`/`inventory-prod` during CD before `helm upgrade`.
   - **JWT Key Format:** Spring Boot requires **DER-encoded** RSA keys in Base64 (`openssl pkcs8 -topk8 -outform DER | base64 -w0` for private; `openssl rsa -pubout -outform DER | base64 -w0` for public) — NOT PEM headers.
   - **Free-Tier Helm Upgrades:** Pass `--no-hooks` when upgrading `kube-prometheus-stack` on `t3.small` nodes to avoid admission hook timeouts under load.
4. In Production, pre-create `inventory-db-secret` in `inventory-prod` from AWS Secrets Manager (`apex-inventory/prod/rds-credentials`).
