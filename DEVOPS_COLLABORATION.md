# DevOps Collaboration & Task Claim Board

> Claim your task here before editing any files. Never commit directly to `main` once feature development begins; use feature branches (`infra/*`, `config/*`, `helm/*`, `cicd/*`).

## 1. Active Task Claims
| Engineer / AI Agent | Task Description | Target Paths | Started At | Status |
|---|---|---|---|---|
| Project Owner / Antigravity | Terraform AWS foundation | `terraform/` | 2026-11-27 | COMPLETED |
| Ahmed Nabil (`@ahmedsiam1`) | Ansible K8s & Bastion setup | `ansible/` | 2026-11-27 | IN PROGRESS |
| Ali Mohamed / Antigravity | Helm charts, observability (Prometheus/Grafana/Loki/Alloy) & ArgoCD | `helm/`, `ansible/roles/k8s_master/` | 2026-11-28 | COMPLETED (Local Validated) |
| Mohamed / Antigravity | GitHub Actions CI/CD (Deploy & Destroy Pipelines) | `.github/workflows/`, `terraform/modules/lambda_apigw/`, `docs/CICD_OIDC_AND_ENVIRONMENTS.md`, `handoffs/mohamed/cicd-pipelines/` | 2026-11-29 | COMPLETED |
| Mohamed / Antigravity | SonarQube Docker & CI workflow (`cicd/sonarqube`) | `docker-compose.sonarqube.yml`, `sonar-project.properties`, `.github/workflows/sonarqube.yml`, `scripts/run-sonarqube-local.sh` | 2026-11-29 | IN PROGRESS (Ready for local Docker run & push) |

## 2. Completed Milestones
| Date | Contributor | Branch | Commit | Scope / What Was Done | Verification Passed |
|---|---|---|---|---|---|
| 2026-11-27 | Project Architect / Antigravity | `main` | Initial | Created DevOps repository structure, handbook, audit log, and handoff templates | Structure verified |
| 2026-11-29 | Mohamed / Antigravity | `cicd/deploy-destroy-pipelines` | Pending PR | Implemented `.github/workflows/deploy.yml`, `.github/workflows/destroy.yml`, App repo `trigger-deployment.yml`, Lambda Terraform `lifecycle` compatibility, OIDC/environment docs, and handoff report | `git diff --check` & static workflow/security/heredoc/backend checks passed |

## 3. Known Blockers & Cross-Team Notes
- **Databases:** RDS PostgreSQL 16 hosts a single database (`inventory_db`) with two logically isolated schemas: `public` (Inventory Service) and `notification` (Notification Lambda), per ADR-010 (no cross-schema foreign keys). Secrets Manager stores credentials at `apex-inventory/dev/rds-credentials`.
- **Routing:** CloudFront routes `/*` to S3 (OAC), `/api/v1/*` to Public ALB → K8s NGINX Ingress (NodePort `30080`), and `/api/notifications/*` to API Gateway → Notification Lambda.
- **K8s Hosting:** Self-managed Kubernetes (`k3s` recommended on `t3.small` / ~1905 MB RAM) on private EC2s (not EKS); outbound internet routes through Bastion NAT (`t3.micro`), and Ansible connects via Bastion `ProxyJump` using `depi-task.pem`.
