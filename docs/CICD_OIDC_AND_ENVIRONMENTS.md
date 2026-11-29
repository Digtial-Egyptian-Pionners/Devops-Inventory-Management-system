# Apex Inventory — CI/CD OIDC, Environments & GitOps Setup

This guide documents the security, AWS OIDC, GitHub Environments, and remote-state prerequisites for:
- `.github/workflows/deploy.yml` (Automated Deployment Pipeline)
- `.github/workflows/destroy.yml` (Manual Destroy Pipeline)
- `handoffs/mohamed/cicd-pipelines/app-repo/.github/workflows/trigger-deployment.yml` (Application Repository Dispatch Trigger)

---

## 1. AWS OIDC & Least-Privilege IAM Roles (`eu-west-3`)

Create the GitHub Actions OIDC identity provider (`token.actions.githubusercontent.com`) in AWS IAM if not already present.

### 1.1 Trust Policy (DevOps Repository Only)

Restrict `sts:AssumeRoleWithWebIdentity` to `Digtial-Egyptian-Pionners/Devops-Inventory-Management-system`:

- **Deploy Role (`apex-inventory-dev-github-deploy-role`):**
  Allow `environment:development` (and `ref:refs/heads/main` if needed):
  ```json
  {
    "Version": "2012-10-17",
    "Statement": [
      {
        "Effect": "Allow",
        "Principal": {
          "Federated": "arn:aws:iam::<ACCOUNT_ID>:oidc-provider/token.actions.githubusercontent.com"
        },
        "Action": "sts:AssumeRoleWithWebIdentity",
        "Condition": {
          "StringEquals": {
            "token.actions.githubusercontent.com:aud": "sts.amazonaws.com"
          },
          "StringLike": {
            "token.actions.githubusercontent.com:sub": [
              "repo:Digtial-Egyptian-Pionners/Devops-Inventory-Management-system:environment:development"
            ]
          }
        }
      }
    ]
  }
  ```

- **Destroy Role (`apex-inventory-dev-github-destroy-role`):**
  Restrict ONLY to the destroy environments (`development-k8s-destroy`, `development-infra-destroy`) and `ref:refs/heads/main` (for the pre-approval plan job):
  ```json
  {
    "Version": "2012-10-17",
    "Statement": [
      {
        "Effect": "Allow",
        "Principal": {
          "Federated": "arn:aws:iam::<ACCOUNT_ID>:oidc-provider/token.actions.githubusercontent.com"
        },
        "Action": "sts:AssumeRoleWithWebIdentity",
        "Condition": {
          "StringEquals": {
            "token.actions.githubusercontent.com:aud": "sts.amazonaws.com"
          },
          "StringLike": {
            "token.actions.githubusercontent.com:sub": [
              "repo:Digtial-Egyptian-Pionners/Devops-Inventory-Management-system:environment:development-k8s-destroy",
              "repo:Digtial-Egyptian-Pionners/Devops-Inventory-Management-system:environment:development-infra-destroy",
              "repo:Digtial-Egyptian-Pionners/Devops-Inventory-Management-system:ref:refs/heads/main"
            ]
          }
        }
      }
    ]
  }
  ```

### 1.2 Least-Privilege Deploy Permissions

Grant `apex-inventory-dev-github-deploy-role` ONLY:
- `ecr:GetAuthorizationToken` (`*`) and `ecr:BatchCheckLayerAvailability`, `ecr:CompleteLayerUpload`, `ecr:InitiateLayerUpload`, `ecr:PutImage`, `ecr:UploadLayerPart`, `ecr:DescribeRepositories`, `ecr:DescribeImages` on `arn:aws:ecr:eu-west-3:<ACCOUNT_ID>:repository/apex-inventory-dev-inventory-service`
- `lambda:UpdateFunctionCode`, `lambda:GetFunction`, `lambda:GetFunctionConfiguration` on `arn:aws:lambda:eu-west-3:<ACCOUNT_ID>:function:apex-inventory-dev-notification-handler` (no `UpdateFunctionConfiguration`, `DeleteFunction`, or `iam:PassRole`)
- `s3:ListBucket`, `s3:GetBucketPublicAccessBlock`, `s3:PutObject`, `s3:DeleteObject` on `arn:aws:s3:::apex-inventory-dev-frontend-<ACCOUNT_ID>` and `/*`
- `cloudfront:CreateInvalidation`, `cloudfront:GetInvalidation`, `cloudfront:GetDistribution`, `cloudfront:ListDistributions`
- `ec2:DescribeInstances`, `apigatewayv2:GET` (if Terraform remote outputs are not yet enabled)
- Read-only Terraform state bucket access (`s3:GetObject`, `s3:ListBucket` on `apex-inventory-terraform-state`)

---

## 2. GitHub Environments, Secrets & Variables

### 2.1 Protected Environments (DevOps Repository)

| Environment | Purpose | Recommended Protection Rules |
|---|---|---|
| `development` | Automated deploy (`deploy.yml`) | Restrict deployment branches if desired; optional reviewer approval |
| `development-k8s-destroy` | Manual Scope A Helm/K8s uninstall (`destroy.yml`) | Require 1+ reviewer approval |
| `development-infra-destroy` | Manual Scope B Terraform destroy apply (`destroy.yml`) | Require 2+ reviewer approvals + `main` branch only |

### 2.2 DevOps Repository Secrets & Variables

**Secrets:**
- `AWS_DEPLOY_ROLE_ARN` — ARN of `apex-inventory-dev-github-deploy-role`
- `AWS_DESTROY_ROLE_ARN` — ARN of `apex-inventory-dev-github-destroy-role` (optional fallback to `AWS_DEPLOY_ROLE_ARN`)
- `BASTION_SSH_KEY` — Private SSH key (`depi-task.pem`) for `ubuntu@<bastion_public_ip>` to run `kubectl`/`helm` against the private Kubernetes cluster
- `APP_REPO_READ_TOKEN` — (Required only if Application Repository becomes private) fine-grained PAT with `Contents: Read` on `Restaurant-Inventory-Branches-Management-system`
- `GITOPS_PR_TOKEN` — (Optional) GitHub App / PAT with `Contents: Write` & `Pull requests: Write` on `Devops-Inventory-Management-system` if `GITHUB_TOKEN` cannot trigger downstream PR checks

**Variables (optional overrides when `terraform/backend.tf` is not yet configured):**
- `ECR_REPOSITORY_URL`
- `LAMBDA_FUNCTION_NAME`
- `S3_FRONTEND_BUCKET_NAME`
- `CLOUDFRONT_DISTRIBUTION_ID`
- `CLOUDFRONT_DOMAIN_NAME`
- `API_GATEWAY_ENDPOINT`
- `BASTION_PUBLIC_IP`
- `GITOPS_PR_WAIT_SECONDS` (default: `900`)

### 2.3 Application Repository Secrets / Variables

In `Digtial-Egyptian-Pionners/Restaurant-Inventory-Branches-Management-system`:
- **Option A (Recommended — GitHub App):**
  - Variable `DEVOPS_DISPATCH_APP_ID`
  - Secret `DEVOPS_DISPATCH_APP_PRIVATE_KEY`
  - App permissions: `Contents: Read & Write` (required by GitHub API for `repository_dispatch`) on `Devops-Inventory-Management-system` ONLY
- **Option B (Fine-Grained PAT):**
  - Secret `DEVOPS_DISPATCH_TOKEN` scoped exclusively to `Devops-Inventory-Management-system` with `Contents: Read & Write` (and `Metadata: Read`)

---

## 3. GitOps Branch Protection & Manual PR Approval

`helm/third-party/argocd/application-inventory-dev.yaml` tracks `targetRevision: main`.
Stage G in `deploy.yml` **never pushes directly to `main`**:
1. It updates `image.tag` in `helm/environments/development/values.yaml` on branch `gitops/deploy-dev-<short_sha>`.
2. It opens a Pull Request against `main` and waits for merge (`GITOPS_PR_WAIT_SECONDS`, default 15 minutes).
3. **Manual Approval Step:** When branch protection requires reviewer approval on `main`, a maintainer reviews and approves/merges the GitOps PR. Once merged, Stage G triggers a hard refresh on `argocd/inventory-service-dev`, waits for `Synced` + `Healthy`, verifies `kubectl rollout status`, and runs Stage H health checks.

---

## 4. Mandatory Remote State Before Scope B Full Infrastructure Destroy

`terraform/backend.tf.example` is currently inactive (only an example file exists).
Scope B (`full-infrastructure` in `.github/workflows/destroy.yml`) **refuses to run** until remote state + locking are enabled:
1. Provision a dedicated versioned, encrypted S3 bucket (`apex-inventory-terraform-state`) in `eu-west-3` outside the root Terraform stack.
2. Copy `terraform/backend.tf.example` to `terraform/backend.tf` with `use_lockfile = true` (Terraform `>= 1.10`) or `dynamodb_table`.
3. Migrate existing state via `terraform init -migrate-state` and commit `terraform/backend.tf` to `main`.
