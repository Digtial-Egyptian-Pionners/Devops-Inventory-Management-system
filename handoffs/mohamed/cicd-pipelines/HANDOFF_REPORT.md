# Handoff Report: CI/CD Deploy & Destroy Pipelines

- **Author / Engineer:** Mohamed
- **AI Assistant Used:** Antigravity (Gemini 4 Hydrogen)
- **Date Completed:** 2026-11-29
- **Branch / PR Merged:** `cicd/deploy-destroy-pipelines` / Pending PR to `main`

---

## 1. Executive Summary

Implemented the two core GitHub Actions CI/CD pipelines in the DevOps repository (`deploy.yml` and `destroy.yml`), along with the cross-repository dispatch workflow artifact for the Application repository (`trigger-deployment.yml`), AWS OIDC/environment setup documentation, and Terraform Lambda lifecycle compatibility (`ignore_changes` on `filename` and `source_code_hash`).

---

## 2. Resources & Files Created / Modified

- **DevOps Repository Workflows:**
  - `.github/workflows/deploy.yml` — Automated Deployment Pipeline triggered by `repository_dispatch` (`application-main-push`), implementing Stages A–I (payload validation, exact-SHA checkout, Maven/Vitest/Vite/Lambda-ZIP/bridge-class builds, AWS OIDC `eu-west-3`, ECR immutable SHA image push, Lambda code-only update, private S3 sync + CloudFront invalidation, GitOps PR to `helm/environments/development/values.yaml`, ArgoCD sync + Kubernetes rollout verification via Bastion, live endpoint health checks, and deployment summary).
  - `.github/workflows/destroy.yml` — Manual Destroy Pipeline (`workflow_dispatch` only) with Scope A (`kubernetes-application` allowlisted Helm uninstall / app resource cleanup in `inventory-dev` without touching EC2/RDS/VPC/ALB/ArgoCD/monitoring/Terraform state) and Scope B (`full-infrastructure` blocked unless remote S3 backend + locking + workspace are verified, previewing destroy plan before protected GitHub Environment approval).
- **Terraform Lifecycle Compatibility:**
  - `terraform/modules/lambda_apigw/main.tf` — Added `lifecycle { ignore_changes = [filename, source_code_hash] }` on `aws_lambda_function.notification` so direct CI/CD code updates are not overwritten by `placeholder.zip` on subsequent Terraform runs.
- **Application Repository Trigger Workflow (Staged for Application Repo):**
  - `handoffs/mohamed/cicd-pipelines/app-repo/.github/workflows/trigger-deployment.yml` — Lightweight `push` to `main` workflow dispatching `application-main-push` to `Digtial-Egyptian-Pionners/Devops-Inventory-Management-system` using a GitHub App token or restricted fine-grained PAT.
- **Documentation & Collaboration Logs:**
  - `docs/CICD_OIDC_AND_ENVIRONMENTS.md` — AWS IAM OIDC trust/permission policies, GitHub Environments (`development`, `development-k8s-destroy`, `development-infra-destroy`), secrets/variables, GitOps PR manual approval flow, and S3 remote-state prerequisites.
  - `DEVOPS_COLLABORATION.md` & `AI_ACTIVITY_AUDIT_LOG.md`

---

## 3. How to Deploy / Run This Service

### Step 1: Configure AWS OIDC, Environments & Secrets
Follow [`docs/CICD_OIDC_AND_ENVIRONMENTS.md`](../../../docs/CICD_OIDC_AND_ENVIRONMENTS.md) to:
1. Create the GitHub OIDC provider and least-privilege IAM roles (`AWS_DEPLOY_ROLE_ARN`, `AWS_DESTROY_ROLE_ARN`) in `eu-west-3`.
2. Create protected GitHub Environments (`development`, `development-k8s-destroy`, `development-infra-destroy`) with required reviewers.
3. Add `BASTION_SSH_KEY` (and `APP_REPO_READ_TOKEN` if App repo becomes private) in DevOps repo secrets.

### Step 2: Install Trigger Workflow in Application Repository
Copy `handoffs/mohamed/cicd-pipelines/app-repo/.github/workflows/trigger-deployment.yml` into `.github/workflows/trigger-deployment.yml` in `Digtial-Egyptian-Pionners/Restaurant-Inventory-Branches-Management-system`, and configure `DEVOPS_DISPATCH_APP_ID` + `DEVOPS_DISPATCH_APP_PRIVATE_KEY` (or `DEVOPS_DISPATCH_TOKEN`).

### Step 3: Enable Remote State Before Using Destroy Scope B
Rename and apply `terraform/backend.tf.example` -> `terraform/backend.tf` with a dedicated versioned S3 state bucket and `use_lockfile = true` (or DynamoDB lock table), then migrate state via `terraform init -migrate-state`. Scope B (`full-infrastructure`) intentionally blocks execution until remote state and locking are verified.

---

## 4. Verification Evidence & Tests Passed

- [x] `git diff --check` — **PASS (exit 0)** (no trailing whitespace, conflict markers, or formatting errors)
- [x] PowerShell structural, trigger, heredoc-indentation, and secret-hygiene checks across `.github/workflows/deploy.yml`, `.github/workflows/destroy.yml`, `trigger-deployment.yml`, and `terraform/modules/lambda_apigw/main.tf` — **PASS (exit 0)**
- [x] Confirmed Scope B Terraform backend safety check correctly detects absence of active `backend "s3"` in `terraform/*.tf` (only `backend.tf.example` exists) and blocks unverified local-state destruction.
- [ ] Live Maven (`./mvnw`), Vitest/Vite (`npm`), Docker build, `terraform validate`, `helm lint`, and live GitHub Actions workflow execution — **NOT RUN LOCALLY** (`mvn`, `node`, `terraform`, `helm`, and running Docker daemon were not available in this Windows workspace; prior module test passes in Application Repo and Helm lint/template passes in DevOps Repo were documented by upstream contributors and will run automatically inside `deploy.yml` on `ubuntu-latest`).

---

## 5. Key Findings & Cross-Team Notes

1. **Lambda Environment Variables Alignment:** `terraform/modules/lambda_apigw/main.tf` defines `NOTIFICATION_DB_URL`, `NOTIFICATION_DB_SCHEMA`, and `NOTIFICATION_DB_SECRET_ARN`, whereas `NotificationDatabaseSettings.java` currently requires `NOTIFICATION_DB_URL`, `NOTIFICATION_DB_USERNAME`, and `NOTIFICATION_DB_PASSWORD`. `deploy.yml` Stage E uses `aws lambda update-function-code` exclusively (never `update-function-configuration`), preserving live Lambda environment variables, IAM role, VPC config, and API Gateway setup.
2. **ArgoCD & GitOps Branch Protection:** `helm/third-party/argocd/application-inventory-dev.yaml` tracks `targetRevision: main`. Stage G creates a `gitops/deploy-dev-<short_sha>` PR instead of pushing to `main`; if branch protection requires manual reviewer approval, a maintainer must approve/merge that PR during the wait window (`GITOPS_PR_WAIT_SECONDS`, default `900`s) before ArgoCD sync and K8s rollout verification complete.
3. **Notification Bridge vs Lambda Package:** Stage B compiles `docker/notification-bridge/NotificationBridgeServer.java` into `services/notification-service/target/bridge-classes` (matching `services/notification-service/Dockerfile`) and packages the shaded Lambda uber-JAR under `lib/` inside `notification-lambda.zip` for Java 21 AWS Lambda deployment.

---

## 6. Known Limitations or Next Steps

1. Push `cicd/deploy-destroy-pipelines` and open a PR to `main` in the DevOps repository.
2. Commit `trigger-deployment.yml` into `Digtial-Egyptian-Pionners/Restaurant-Inventory-Branches-Management-system`.
3. Provision AWS IAM OIDC roles, GitHub Environments, and `terraform/backend.tf` before running live `deploy.yml` or Scope B `destroy.yml`.
