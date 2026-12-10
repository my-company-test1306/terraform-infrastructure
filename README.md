# Terraform Infrastructure

This repository provisions a Google Cloud Storage assets bucket for each of
`dev`, `stg`, and `prod`. The environment tfvars intentionally target the same
GCP project for this test case; bucket names remain environment-specific.

## Deployment

Run **Terraform Deployment Pipeline** from GitHub Actions. Choose the inclusive
environment range, branch, and `plan` or `apply`. Promotion is sequential
(`dev` → `stg` → `prod`). Apply is allowed only when the workflow is dispatched
from `main` with `branch=main`; a production apply also requires
`confirm_prod_apply=APPLY-PROD` and two approvals from users other than the
initiator. Pull requests do not run deployment actions.

Each GitHub environment (`dev`, `stg`, `prod`) must define `WIF_PROVIDER`,
`WIF_SERVICE_ACCOUNT`, `GCP_PROJECT_ID`, and `APPROVERS`. `TF_STATE_BUCKET` is
optional; otherwise the workflow expects `tf-state-1306-<environment>`. The
state buckets must already exist and be protected with appropriate IAM,
versioning, and retention controls. Workload Identity Federation and service
account permissions are managed outside this repository.

The separate **Verify GCP WIF Authentication** workflow is a manual smoke test
for the `prod` GitHub environment. Its environment-scoped variables and
protection rules should match those used by deployment. Confirm that the
external GCP WIF attribute condition accepts the repository/ref/environment
claims before relying on the test.

## Validation and dependency updates

The deployment workflow runs Terraform formatting and validation, TFLint,
Trivy, and Checkov before environment jobs. Terraform is 1.17.3, the Google
provider is locked to 8.12.0, TFLint is 0.66.0, and Trivy is 0.77.0. GitHub
Actions are pinned to commit SHAs. Checkov intentionally skips `CKV_GCP_62`
and `CKV_GCP_63`. There is no separate pull-request validation workflow.

The committed `.terraform.lock.hcl` pins provider selections and checksums; CI
uses `-lockfile=readonly` so it cannot change the lock. To update providers,
run `terraform init -upgrade`, review the lockfile diff, and commit it with the
related Terraform change.

Local checks (install the corresponding tools first):

```sh
terraform fmt -check -diff .
terraform fmt -check -recursive -diff modules
terraform init -backend=false -input=false -lockfile=readonly
terraform validate
tflint --init --config=.tflint.hcl
tflint --recursive --config=.tflint.hcl
checkov -d . --framework terraform
trivy fs --scanners misconfig,secret --severity HIGH,CRITICAL .
```
