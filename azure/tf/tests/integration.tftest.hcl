test {
  parallel = true
}

variables {
  databricks_host   = run.test_initializer.outputs.spoke_workspace_info["workspace_url"]
  sra_tag           = "SRA Test Suite"
  catalog_name      = run.test_initializer.outputs.spoke_workspace_catalog
  open_test_job     = false
  auth_profile_name = "tmp-azure-sra-testing"
  # DATABRICKS_CONFIG_PROFILE references the auth_profile run (not var.auth_profile_name) so that every run that uses
  # this environment depends on it. With parallel = true, a run without this dependency can start before the login
  # completes, and the profile can be deleted at teardown before `databricks bundle destroy` runs.
  environment = {
    DATABRICKS_HOST           = run.test_initializer.outputs.spoke_workspace_info["workspace_url"]
    DATABRICKS_BUNDLE_ENGINE  = "direct"
    DATABRICKS_CONFIG_PROFILE = run.auth_profile.auth_profile_name
    BUNDLE_VAR_node_type_id   = run.classic_cluster_spoke.node_type_id
    BUNDLE_VAR_spark_version  = run.classic_cluster_spoke.spark_version
    BUNDLE_VAR_sra_tag        = var.sra_tag
    BUNDLE_VAR_catalog_name   = var.catalog_name
    BUNDLE_VAR_cluster_id     = run.classic_cluster_spoke.cluster_id
  }
}

# Run the test initializer to get the outputs of the cloud root directory (read through its configured backend + workspace)
run "test_initializer" {
  state_key = "test_initializer"
  command   = apply
  module {
    source = "../../common/tests/test_initializer"
  }
}

# Create an ephemeral Databricks CLI auth profile for the bundle commands to use
run "auth_profile" {
  state_key = "auth_profile"
  command   = apply
  module {
    source = "../../common/tests/auth_profile"
  }
  variables {
    auth_profile_name = var.auth_profile_name
    host              = "https://${run.test_initializer.outputs.spoke_workspace_info["workspace_url"]}"
  }
}

# Provision a small autoscaling classic cluster suitable for test jobs
# Covers:
# - Creating a classic cluster
run "classic_cluster_spoke" {
  state_key = "classic_cluster_spoke"
  command   = apply
  module {
    source = "../../common/tests/classic_cluster"
  }
  variables {
    tags = {
      SRA = var.sra_tag
    }
  }
}

# Deploy the bundle located at `sra_bundle_test/bundle` via `databricks bundle deploy --auto-approve` and destroy it on cleanup.
# When enable_lakebase is true, also deploy the Lakebase bundle located at `sra_bundle_test/lakebase_bundle`.
# This is temporary until lakebase is supported in all environments
# Covers:
# - Creating jobs, notebooks, experiments, models
# - Creating a Lakebase database instance (only when enable_lakebase is true)
run "bundle_deploy" {
  state_key = "bundle_deploy"
  command   = apply
  module {
    source = "../../common/tests/sra_bundle_test"
  }
  variables {
    enable_lakebase = run.test_initializer.enable_lakebase
  }
}

# Run the Spark basic job
# Covers:
# - Running a Spark basic job
# - Creating a UC Schema
# - Creating a UC Table
# - Writing to a UC Table
# - Reading from a UC Table
run "spark_basic" {
  state_key = "bundle_spark_basic"
  command   = apply
  module {
    source = "../../common/tests/bundle_run"
  }
  variables {
    bundle_job_name = "spark_basic"
    working_dir     = run.bundle_deploy.working_dir
  }
}

# Run the ML workflow classic job
# Covers:
# - Creating a UC Table
# - Writing to a UC Table
# - Reading from a UC Table
# - Registering a model (tests blob endpoints for storage accounts)
# - Access to sample data (nyc taxi data)

run "ml_workflow_classic" {
  state_key = "bundle_ml_workflow_classic"
  command   = apply
  module {
    source = "../../common/tests/bundle_run"
  }
  variables {
    bundle_job_name = "ml_workflow_classic"
    working_dir     = run.bundle_deploy.working_dir
  }
}

# Run the ML cleanup classic job
# Covers:
# - Deleting a model from classic
run "ml_cleanup_classic" {
  state_key = "bundle_ml_cleanup_classic"
  command   = apply
  module {
    source = "../../common/tests/bundle_run"
  }
  variables {
    depends         = run.ml_workflow_classic.depends
    bundle_job_name = "model_cleanup_classic"
    working_dir     = run.bundle_deploy.working_dir
    open_test_job   = false
  }
}

# Run the ML workflow serverless job
# Covers (from serverless):
# - Creating a UC Table
# - Writing to a UC Table
# - Reading from a UC Table
# - Registering a model (tests blob endpoints for storage accounts)
# - Access to sample data (nyc taxi data)

run "ml_workflow_serverless" {
  state_key = "bundle_ml_workflow_serverless"
  command   = apply
  module {
    source = "../../common/tests/bundle_run"
  }
  variables {
    bundle_job_name = "ml_workflow_serverless"
    working_dir     = run.bundle_deploy.working_dir
  }
}

# Run the ML cleanup serverless job
# Covers:
# - Deleting a model from serverless
run "ml_cleanup_serverless" {
  state_key = "bundle_ml_cleanup_serverless"
  command   = apply
  module {
    source = "../../common/tests/bundle_run"
  }
  variables {
    depends         = run.ml_workflow_serverless.depends
    bundle_job_name = "model_cleanup_serverless"
    working_dir     = run.bundle_deploy.working_dir
    open_test_job   = false
  }
}


# Run the Lakebase connectivity job. Skipped (no resources applied) when enable_lakebase is false.
# Set enable_lakebase with `terraform test -var enable_lakebase=false` in environments where Lakebase is not available.
# Covers:
# - Connecting to Lakebase from classic
run "lakebase_connectivity" {
  state_key = "bundle_lakebase_connectivity"
  command   = apply
  module {
    source = "../../common/tests/bundle_run"
  }
  variables {
    enabled         = run.test_initializer.enable_lakebase
    bundle_job_name = "lakebase"
    working_dir     = run.bundle_deploy.lakebase_working_dir
  }
}
