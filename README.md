# Terraform Infrastructure

This repository provisions one Google Cloud Storage (GCS) application-assets
bucket in each of three environments: `dev`, `stg`, and `prod`. Terraform
configuration is shared between environments; each environment's `.tfvars`
files supply its values.

The GitHub Actions deployment pipeline is manually dispatched. It validates
Terraform, creates environment-specific plans, scans planned resources with
security tools and OPA, optionally estimates costs with Infracost, and can
apply an approved saved plan. Pull requests do not currently run a separate
Terraform validation or cost-estimation workflow.

## Repository structure

```text
.
├── .github/
│   └── workflows/
│       ├── terraform-deploy-orchestrator.yaml  # Manual promotion workflow
│       ├── terraform-env.yaml                  # Reusable plan/apply workflow
│       └── verify-gcp-wif.yml                  # Manual GCP WIF smoke test
├── modules/
│   └── app-bucket/
│       ├── main.tf                             # Reusable GCS bucket resource
│       ├── variables.tf                        # Module inputs
│       ├── outputs.tf                          # Bucket name and URI
│       └── versions.tf                         # Module Terraform/provider requirements
├── policy/
│   └── terraform.rego                          # OPA policies for Terraform plan JSON
├── terraform-inputs/
│   ├── dev/
│   │   ├── dev.tfvars
│   │   └── bucket.tfvars
│   ├── stg/
│   │   └── stg.tfvars
│   └── prod/
│       └── prod.tfvars
├── backend.tf                                  # GCS remote-state backend
├── main.tf                                     # Root module and shared labels
├── outputs.tf                                  # Root outputs
├── providers.tf                                # Google provider configuration
├── variables.tf                                # Root module inputs and validation
├── versions.tf                                 # Terraform/provider constraints
├── .terraform-version                          # Terraform CLI version used in CI
├── .terraform.lock.hcl                         # Locked provider selections/checksums
├── .tflint.hcl                                 # Terraform and Google TFLint rules
├── .checkov.yaml                               # Checkov settings and skipped checks
└── .gitignore                                  # Local state and CI temporary files
```

### Terraform configuration

- The root module in `main.tf` sets common labels and calls
  `modules/app-bucket`.
- `providers.tf` configures the Google provider using the root `project_id`
  and `region` variables.
- `versions.tf` and `modules/app-bucket/versions.tf` declare Terraform and
  provider constraints. `.terraform-version` selects Terraform `1.17.3` for
  the workflows; `.terraform.lock.hcl` locks the Google provider to the
  reviewed version and checksums.
- `backend.tf` selects the GCS backend. The workflow supplies the backend
  bucket and uses the `terraform/state` prefix.
- `variables.tf` defines inputs for the root module, including an allowed
  environment list of `dev`, `stg`, and `prod`.
- `outputs.tf` exposes the active environment and the bucket name and `gs://`
  URI.

The `app-bucket` module creates a GCS bucket with uniform bucket-level access,
public access prevention set to `enforced`, object versioning enabled, and
labels. Its lifecycle rule deletes archived object versions after the
configured number of newer versions. The module outputs the bucket name and
URL. `force_destroy` is configurable; it is disabled for staging and production
and enabled in the current development inputs.

All `.tfvars` files in an environment directory are loaded by the deployment
workflow in filename order. For `dev`, `dev.tfvars` supplies the environment
values and `bucket.tfvars` overrides `app_prefix`; staging and production use
their respective single files. The checked-in files currently target the same
GCP project for this test setup. Verify and change `project_id` values before
using this configuration for isolated or production projects.

### Tooling and policy configuration

- `.tflint.hcl` enables the recommended Terraform rules and the Google ruleset.
- `.checkov.yaml` configures Terraform checks and intentionally skips
  `CKV_GCP_62` and `CKV_GCP_63`.
- `policy/terraform.rego` contains the repository's OPA policy rules. Conftest
  evaluates these rules against the JSON representation of an actual
  Terraform plan, not just the source files.
- `.gitignore` excludes local Terraform state, generated plans, logs, and
  temporary workflow files. Do not commit state, credentials, or plan files.

## Deployment prerequisites

### Google Cloud

Before deploying, configure Workload Identity Federation (WIF) between GitHub
Actions and Google Cloud. The target service account must have only the
permissions needed to read/update the Terraform state bucket and manage the
resources in the target project. WIF, service accounts, IAM, and state buckets
are managed outside this repository.

Create a separate state bucket for each environment, or explicitly configure
an existing bucket for each environment. State buckets must exist before the
workflow runs and should have appropriate IAM, versioning, and retention
controls.

### GitHub environments and variables

Create GitHub Actions environments named `dev`, `stg`, and `prod`. In each
environment configure these **variables**:

| Variable | Purpose |
| --- | --- |
| `WIF_PROVIDER` | Full Google Workload Identity Provider resource name |
| `WIF_SERVICE_ACCOUNT` | Google service account to impersonate |
| `GCP_PROJECT_ID` | GCP project used by the deployment workflow |
| `APPROVERS` | GitHub usernames allowed to approve apply requests |
| `TF_STATE_BUCKET` | Optional override for the environment's state bucket |

If `TF_STATE_BUCKET` is not set, the workflow uses
`tf-state-1306-<environment>` (for example, `tf-state-1306-dev`).

Add `INFRACOST_API_KEY` as a **secret** in each environment to enable
Infracost. It is optional: without it, policy/security checks still run and
the plan summary records that the cost estimate was skipped. Obtain the key
from Infracost; never commit it to the repository or place it in a `.tfvars`
file. The deployment orchestrator explicitly forwards this secret to the
reusable environment workflow, where the matching GitHub environment is
selected for the plan job.

Configure GitHub environment protection rules as appropriate for your
organization. The deployment workflow also uses GitHub issues for an
explicit apply approval gate; the `APPROVERS` list must contain the intended
reviewers.

## GitHub Actions workflows

### Terraform Deployment Pipeline

Run **Terraform Deployment Pipeline** from the Actions tab. It accepts:

- `start_env` and `end_env`: inclusive environment range (`dev`, `stg`, `prod`)
  for sequential promotion.
- `branch`: branch to deploy. The workflow resolves it to a commit SHA and
  checks out that immutable revision in downstream jobs.
- `action`: `plan` or `apply`.
- `refresh_only`: optionally create a refresh-only plan.
- `confirm_prod_apply`: must be set to `APPLY-PROD` when an apply range
  includes production.

The workflow rejects an apply unless it was dispatched from `main` and
`branch` is `main`. An apply promotes sequentially from `dev` to `stg` to
`prod`; a later environment starts only after the previous selected stage
succeeds or is skipped. Production apply requires the explicit confirmation
above, two approvals, and excludes the workflow initiator from those
approvals. Dev and staging require one approval each.

The orchestrator first validates inputs and runs static checks. Each selected
environment then runs the reusable workflow:

1. Authenticate to GCP with WIF and initialize Terraform with that
   environment's state bucket.
2. Load all `.tfvars` files in the environment directory and create a plan.
3. If there are changes, export plan JSON and run the resolved-plan security
   checks and OPA policy gate. If an Infracost key is configured, estimate
   monthly cost from the plan and write the result to the workflow summary.
4. For `apply`, upload the exact plan binary to GCS and record its SHA-256.
   The workflow opens an issue-based approval gate before applying.
5. After approval, download and verify the saved plan's SHA-256, then apply
   that exact plan. A cleanup job removes the saved plan from GCS.

The workflow's plan and apply jobs use environment-scoped credentials. The
saved plan is used for apply rather than creating a new plan after approval.
Terraform state and plan files can contain sensitive data; access to the state
bucket and workflow logs should be restricted accordingly.

### Validation and security checks

The orchestrator runs these checks before deployment:

- `terraform fmt` checks formatting for the root and `modules`.
- `terraform init -backend=false` and `terraform validate` validate the root
  configuration without connecting to the remote backend.
- TFLint runs recursively with the configured Google ruleset.
- Trivy scans the repository for high/critical IaC misconfigurations and
  secrets.
- Checkov scans Terraform configuration.

For plans that contain changes, the reusable environment workflow additionally
runs Trivy and Checkov against the resolved plan. Checkov is soft-fail in
`dev`, but blocks `stg` and `prod`; the Trivy plan scan blocks all environments.

### OPA policies and Conftest

`policy/terraform.rego` currently denies planned `google_storage_bucket`
resources that:

- do not enable uniform bucket-level access;
- do not enforce public access prevention;
- do not enable object versioning; or
- have `force_destroy = true` while labeled `environment = "prod"`.

The workflow downloads Conftest `0.71.1` and verifies the archive against its
SHA-256 checksum before running the policy gate. A policy violation fails the
environment plan, so the apply approval and apply jobs cannot proceed.

To add or change a rule, edit `policy/terraform.rego` and keep its messages
actionable. Validate the rule against representative plan JSON before relying
on it in deployment. The local command, after generating `tfplan.json`, is:

```sh
conftest test tfplan.json --policy policy
```

### Infracost

When the environment has an `INFRACOST_API_KEY` secret, the plan workflow uses
Infracost to estimate the monthly cost from `tfplan.json` and appends the
table output to the GitHub Actions summary. This runs for environment plans
that contain changes. It does not currently post a pull-request comment,
because this repository has no pull-request validation workflow.

### Verify GCP WIF Authentication

Run **Verify GCP WIF Authentication** to test WIF against the `prod`
environment. It authenticates, displays selected OIDC claim and generated
credential configuration fields for troubleshooting, mints an OAuth token,
and describes the configured GCP project. Use the same WIF variables and
environment protection configuration as the deployment workflow.

## Local development and validation

Install Terraform `1.17.3`, TFLint, Checkov, Trivy, and Conftest before running
the corresponding checks. From the repository root:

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

For a real plan, use an authorized Google identity, an existing state bucket,
and the correct environment input files. The deployment workflow is the
recommended path because it uses WIF, environment-specific state, approval
gates, saved-plan verification, and cleanup. If creating a plan locally, export
its JSON and run the Conftest command above.

## Provider updates

The committed `.terraform.lock.hcl` pins provider selections and checksums.
CI uses `-lockfile=readonly` so it cannot change the lock file during a run.
To intentionally update providers, run:

```sh
terraform init -upgrade
```

Review the resulting `.terraform.lock.hcl` changes and commit the reviewed
lock-file update with the Terraform changes that require it.
