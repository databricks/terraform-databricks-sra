# ---------------
# Mock providers
# ---------------
mock_provider "aws" {
  # This is used because the mocked data is a random string instead of JSON, causing downstream dependencies to fail.
  # This block overrides the "json" output of ALL aws_iam_policy_document data blocks to use a JSON encoded string.
  mock_data "aws_iam_policy_document" {
    defaults = {
      json = "{\"some_fake\":\"json\"}"
    }
  }
  # This is used to return valid zone names for the us-west-2 zone instead of the random strings that Terraform will
  # generate for mocked tests. Not using this will cause the data block to create an empty list of strings.
  mock_data "aws_availability_zones" {
    defaults = {
      names = ["us-west-2a", "us-west-2b", "us-west-2c", "us-west-2d"]
    }
  }
}

# A mocked databricks provider is added here so that the alias requirement can be met
mock_provider "databricks" {
  alias = "mws"

  # This is used to return valid JSON for the data types of the assume role policy.
  mock_data "databricks_aws_assume_role_policy" {
    defaults = {
      json = "{\"some_fake\":\"json\"}"
    }
  }

}

# Every provider configuration in provider.tf must be mocked here, including each alias (aliases are case-sensitive).
# An unmocked provider is the real provider: its host comes from a mocked (unknown) workspace URL, so it falls back to
# the local Databricks config (DEFAULT profile, DATABRICKS_* env vars) and calls a real workspace during plan.
mock_provider "databricks" {
  alias = "created_workspace"
}
# ---------------

# ---------------
# Variables
# ---------------
# Serverless-only workspace deployment: no AWS account is required, so aws_account_id is null and the
# Hybrid Compute Mode / networking variables are left at values that must be ignored by the plan.
# Note that the below values are not real values.
variables {
  # Required variables
  aws_account_id                    = null
  compute_mode                      = "SERVERLESS"
  databricks_account_id             = "12345678-90ab-cdef-1234-567890abcdef"
  region                            = "us-west-2"
  resource_prefix                   = "my-databricks-dev"
  admin_user                        = "workspace-admin@example.com"
  audit_log_delivery_exists         = false
  enable_security_analysis_tool     = false
  metastore_exists                  = false
  network_configuration             = "isolated"
  vpc_cidr_range                    = "10.0.0.0/16"
  private_subnets_cidr              = ["10.0.1.0/24", "10.0.2.0/24"]
  privatelink_subnets_cidr          = ["10.0.3.0/24", "10.0.4.0/24"]
  public_subnets_cidr               = ["10.0.5.0/24", "10.0.6.0/24"]
  firewall_subnets_cidr             = ["10.0.7.0/24", "10.0.8.0/24"]
  sg_egress_ports                   = ["443", "3306", "6666"]
  cmk_admin_arn                     = null
  deployment_name                   = "my-databricks-workspace"
  compliance_standards              = ["PCI_DSS"]
  create_service_direct_vpce        = false
  custom_vpc_id                     = null
  custom_private_subnet_ids         = null
  custom_sg_id                      = null
  custom_general_access_vpce_id     = null
  custom_scc_relay_vpce_id          = null
  custom_service_direct_vpce_id     = null
  custom_general_access_mws_vpce_id = null
  custom_scc_relay_mws_vpce_id      = null
  custom_service_direct_mws_vpce_id = null
  workspace_display_name            = null
  custom_metastore_name             = null

  # New variables for GovCloud support
  databricks_gov_shard     = null
  aws_partition            = null
  databricks_provider_host = null
}

# ---------------
# Tests
# ---------------
# Serverless-only workspaces create no customer-managed AWS storage; the plan must succeed with a null
# aws_account_id (proving no AWS resource references it). The workspace catalog is still created, using
# Databricks default storage instead of a customer-managed S3 bucket.
run "plan_test" {
  command = plan

  assert {
    condition     = length(aws_cloudtrail.s3_data_events) == 0 && length(aws_s3_bucket.cloudtrail) == 0
    error_message = "The CloudTrail trail and log bucket must be skipped in SERVERLESS mode, which creates no AWS resources."
  }

  assert {
    condition     = length(module.cluster_configuration) == 0
    error_message = "The example cluster must be skipped in SERVERLESS mode."
  }
}

# The empty aws_account_id left in template.tfvars.example must still be accepted in SERVERLESS mode.
run "plan_test_empty_aws_account_id" {
  command = plan

  variables {
    aws_account_id = ""
  }
}

# NOTE: The rejection of compute_mode = "SERVERLESS" in GovCloud is enforced by a precondition on
# databricks_mws_workspaces inside the workspace module. terraform test expect_failures can only
# reference root-module checkable objects, so that combination cannot be asserted here.

# us-gov-east-1 is not a supported region and must be rejected by the region variable validation.
run "unsupported_region_rejected" {
  command = plan

  variables {
    region = "us-gov-east-1"
  }

  expect_failures = [
    var.region,
  ]
}

# In SERVERLESS mode the customer provides the gateway subnet, security group, and role, so SRA still creates no AWS
# resources and needs no aws_account_id.
run "png_customer_resources" {
  command = plan

  variables {
    enable_private_network_gateway = true
    private_network_gateway = {
      cross_account_role_arn = "arn:aws:iam::123456789012:role/my-png-role"
      destinations           = ["db.internal.example.com"]
      security_group_ids     = ["sg-2abcd1234efgh5678"]
      subnet_id              = "subnet-2abcd1234efgh5678"
    }
  }

  assert {
    condition     = length(aws_subnet.png) == 0 && length(aws_security_group.png) == 0 && length(aws_iam_role.png) == 0
    error_message = "No private network gateway AWS resources may be created in SERVERLESS mode."
  }
}

# Without the customer-provided gateway inputs SERVERLESS mode has nothing to build the gateway from.
run "png_missing_customer_resources_rejected" {
  command = plan

  variables {
    enable_private_network_gateway = true
    private_network_gateway = {
      destinations = ["db.internal.example.com"]
      subnet_cidr  = "10.0.9.0/28"
    }
  }

  expect_failures = [
    var.private_network_gateway,
  ]
}
