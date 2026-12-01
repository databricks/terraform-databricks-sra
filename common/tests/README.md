# Common Tests Overview

This directory contains reusable Terraform modules that power the end-to-end integration tests for this repository. Cloud-specific test suites (for example, `aws/tf/tests` and `azure/tf/tests`) orchestrate these modules using Terraform's native testing framework (`terraform test`).

At a high level, the cloud test suite will:
- Initialize context by reading the already-applied environment state (workspace host, catalog name, etc.).
- Provision a small, short‑lived classic cluster for running example workloads.
- Deploy Databricks Asset Bundle resources (jobs, notebooks, experiments, models) defined under `sra_bundle_test/bundle`.
- Deploy the Lakebase bundle defined under `sra_bundle_test/lakebase_bundle`, unless Lakebase is disabled (see [Disabling the Lakebase tests](#disabling-the-lakebase-tests)).
- Execute those bundle jobs (Spark basic, ML workflows, Lakebase connectivity) and optionally open their pages in a browser.

These tests validate that the deployed workspace can execute typical workflows end-to-end.

## Call stack

```mermaid
sequenceDiagram
    participant T as terraform test (aws/tf or azure/tf)
    participant H as tests/integration.tftest.hcl
    participant I as test_initializer
    participant S as cloud root state (configured backend)
    participant C as classic_cluster
    participant B as sra_bundle_test
    participant R as bundle_run *
    participant CLI as Databricks CLI

    T->>H: Start test suite
    H->>I: run apply
    I->>S: terraform output -json
    S-->>I: workspace_host, catalog_name, ...

    H->>C: run apply
    C-->>H: cluster_id, node_type_id, spark_version

    H->>B: run apply
    B->>CLI: bundle deploy --auto-approve
    CLI-->>B: deployed artifacts + working_dir

    Note over CLI: Env includes\nDATABRICKS_HOST and BUNDLE_VAR_*\n(from I, C, and H)

    loop for each bundle job
        H->>R: run apply
        R->>CLI: bundle run <job_name>
        CLI-->>R: job completed
    end
```

## Prerequisites

- Terraform 1.6+ (for `terraform test`).
- Databricks Terraform provider (downloaded automatically by Terraform).
- Databricks CLI v0.218+ (provides `databricks bundle ...`).
- Authentication to Databricks for both Terraform and the CLI:
  - Environment variables or profile for the provider and CLI (for example, `DATABRICKS_HOST`, `DATABRICKS_TOKEN`), or a supported cloud identity flow.
  - Note: If you have already configured your environment for `terraform apply`, `terraform test` should work exactly the same.
- An environment that has already been applied via the cloud root (`aws/tf` or `azure/tf`) so that its state contains required outputs (for example, workspace host, catalog name). Any backend works (local, azurerm, s3, remote/cloud, ...), because the outputs are read with `terraform output -json` in that directory. Select the correct workspace before you run the tests.

## How the tests are orchestrated

Cloud suites in `aws/tf/tests` and `azure/tf/tests` use `.tftest.hcl` files to orchestrate the flow. They pass variables and environment into the modules in this folder. Important patterns you will see in those files:

- A "test initializer" run to read outputs from the cloud root's state (through its configured backend and selected workspace).
- Computation of an `environment` map that is provided to the Databricks CLI Bundles commands, including:
  - `DATABRICKS_HOST`
  - `BUNDLE_VAR_node_type_id`, `BUNDLE_VAR_spark_version`, `BUNDLE_VAR_catalog_name`, `BUNDLE_VAR_sra_tag`, `BUNDLE_VAR_cluster_id`
  - These become available to the bundle via `${var.*}` references in `databricks.yml` and job YAML files.
- Sequential runs that:
  1) deploy the bundle assets, and
  2) run individual bundle jobs like `spark_basic`, `ml_workflow_classic`, `ml_workflow_serverless`, followed by cleanup jobs.

## Modules in this directory

- `test_initializer/`
  - Runs `terraform output -json` in the cloud directory and exposes the output values to the test. This uses the backend and workspace that the cloud root is configured with, so the tests do not need to know where the state is stored. This provides values like workspace host and catalog name without duplicating data sources here.
  - Fails at the first run if the cloud root has no outputs (for example, it is not applied, or the wrong workspace is selected), or if `terraform output` fails (for example, backend authentication has expired).
  - Holds test switches that you can override from the command line, such as `enable_lakebase` (default `true`). Later runs read them from `run.test_initializer.<name>`.

- `auth_profile/`
  - Creates an ephemeral Databricks CLI auth profile for the bundle commands by running `databricks auth login -p <auth_profile_name> --host <host>`, and deletes it (`databricks auth logout --delete`) on cleanup.
  - `databricks auth login` is an interactive OAuth flow: a browser window opens and the login must be completed before the test continues. The suite cannot run unattended.

- `classic_cluster/`
  - Provisions a small autoscaling classic cluster suitable for test jobs.
  - Outputs: `cluster_id`, `node_type_id`, `spark_version`.
  - Uses provider authentication from the environment (for example, `DATABRICKS_HOST`/`DATABRICKS_TOKEN`).

- `sra_bundle_test/`
  - Deploys the bundle located at `sra_bundle_test/bundle` via `databricks bundle deploy --auto-approve` and destroys it on cleanup.
  - Deploys the Lakebase bundle located at `sra_bundle_test/lakebase_bundle` the same way, only when `enable_lakebase` is `true`.
  - Exposes `working_dir` and `lakebase_working_dir` so downstream steps can run bundle jobs from the same folders.

- `bundle_run/`
  - Runs a specific bundle job via `databricks bundle run <job_name>`.
  - Variables:
    - `bundle_job_name` (string): logical job name from the bundle (not the workspace job name).
    - `working_dir` (string): directory containing `databricks.yml`.
    - `environment` (map): passed to the CLI process; must include `DATABRICKS_HOST` and any `BUNDLE_VAR_*` used by the bundle.
    - `open_test_job` (bool): if true, opens the job in a browser before running.
    - `enabled` (bool, default `true`): if false, the job is not run. Use this for jobs whose bundle is not deployed.

## Running the tests

The tests are executed from the cloud-specific Terraform roots so that the relative paths and state lookup work correctly.

Start `terraform test` from inside `aws/tf` or `azure/tf`. Do not use `terraform -chdir=...` from a different directory: `test_initializer` reads the outputs from `path.cwd`, and `path.cwd` is the directory where Terraform starts, before `-chdir` takes effect. If you use `-chdir`, the first run fails with "The cloud root has no outputs" and shows the wrong directory.

Example: Azure
```bash
cd azure/tf
# Ensure your environment is applied and state has required outputs
terraform init
terraform apply

# Run the full integration test suite
terraform test
```

Example: AWS
```bash
cd aws/tf
# Ensure your environment is applied and state has required outputs
terraform init
terraform apply

# Run the full integration test suite
terraform test
```

Notes:
- `terraform test` handles module init automatically for each run block. You do not need to run `terraform init` inside `common/tests/*`.
- The `.tftest.hcl` files may set `open_test_job = false` by default; set it to `true` to open jobs in your web browser while they run.

### Disabling the Lakebase tests

Lakebase is not available in all environments. To skip the Lakebase bundle and its connectivity job, run:

```bash
terraform test -var enable_lakebase=false
# or
TF_VAR_enable_lakebase=false terraform test
```

The `lakebase_connectivity` run still shows as passed, but it applies no resources.

Do not set `enable_lakebase` in a `variables` block of a `.tftest.hcl` file. Values in a test file take precedence over `-var`, so you could then no longer override it from the command line. The default lives in the `test_initializer` module instead.

## What gets validated

- Bundle deploys successfully and jobs can run using values injected via `BUNDLE_VAR_*`.
- A small classic cluster can be created and used by the jobs.
- Basic Spark functionality runs, ML workflow executes (including UC model registry and reading/writing to UC tables), and Lakebase connectivity is reachable (when `enable_lakebase` is `true`).

## Troubleshooting

- Missing or invalid `DATABRICKS_TOKEN`/`DATABRICKS_HOST`:
  - The provider or the CLI will fail to authenticate. Export env vars or configure your Databricks profile.
- `The cloud root has no outputs in the current workspace`:
  - Ensure you have applied the cloud root (`aws/tf` or `azure/tf`), that the correct workspace is selected (`terraform workspace show`), and that the state includes outputs such as workspace host and catalog name.
- `External Program Execution Failed` on `data.external.root_outputs`:
  - `terraform output -json` failed in the cloud root. The error message shows why (for example, the backend needs `terraform init`, or the backend credentials have expired). Run `terraform output` in that directory to reproduce it.
- Databricks command not found:
  - Install/upgrade the Databricks CLI to a version that supports bundles and ensure it’s on your `PATH`.
- The test appears to hang on the `auth_profile` run:
  - It is waiting for the browser login started by `databricks auth login`. Complete the login in the browser window that opened.
- `workspace_id mismatch: the provider is configured with workspace_id ... but the host resolves to workspace ...`:
  - A `DATABRICKS_WORKSPACE_ID` environment variable is set for a different workspace. Unset it (for example, `env -u DATABRICKS_WORKSPACE_ID terraform test`).
