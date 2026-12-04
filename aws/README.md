# Security Reference Architectures (SRA) - Terraform Templates

## Read Before Deploying

SRA is a purpose-built, simplified deployment pattern designed for highly secure and regulated customers.

This architecture includes specific functionalities that may affect certain use cases, as outlined below.

- **No outbound internet traffic**: There is no outbound internet access from the classic compute plane or serverless compute plane.
    - To add packages to classic compute or serverless compute, set up a private repository for scanned packages.
    - Consider using a modern firewall solution to connect to public API endpoints if public internet connectivity is required.

- **Restrictive AWS Resource Policies**: Restrictive endpoint policies have been implemented for the workspace root storage bucket, S3 gateway endpoint, STS interface endpoint, and Kinesis endpoint. These restrictions are continuously refined as the product evolves.
    - Policies can be adjusted to allow access to additional AWS resources, such as other S3 buckets.
    - If you encounter unexpected product behavior due to a policy in this repository, please raise a GitHub issue.

- **Isolated Unity Catalog Securables**: Unity Catalog securables like catalogs, Storage Credentials, and External Locations are isolated to individual workspaces.
    - To share securables between workspaces, update the resources using the [databricks_workspace_binding](https://registry.terraform.io/providers/databricks/databricks/latest/docs/resources/workspace_binding) resource.

## Customizations

Terraform customizations are available to support the baseline deployment of the Security Reference Architecture (SRA). These customizations are organized by provider:

- **Workspace**: Databricks workspace provider (e.g. admin configurations, IP access lists, the Security Analysis Tool, audit log alerting, read-only external locations).
- **AWS**: AWS provider customer-side infrastructure (e.g. Serverless PrivateLink to Git, Kafka, RDS, or S3 — an internal NLB and VPC endpoint service that lets serverless compute reach resources in your network).

These extensions can be found in the top-level [customizations](customizations/customizations.md) folder.

## SRA Component Breakdown and Description

In this section, we break down the core components included in this Security Reference Architecture.

Various `.tf` scripts contain direct links to the Databricks Terraform documentation. You can find the [official documentation here](https://registry.terraform.io/providers/databricks/databricks/latest/docs).

### Network Configuration

The `network_configuration` variable applies to `HYBRID` workspaces only; serverless-only workspaces (`compute_mode = "SERVERLESS"`) create no customer VPC and ignore it. For `HYBRID`, choose from two network configurations for your workspaces: **isolated** or **custom**.

- **Isolated (Default)**: Opting for 'isolated' prevents any traffic to the public internet, limiting traffic to AWS private endpoints for AWS services or the Databricks control plane.
   - **NOTE**: SRA disables legacy Hive metastore access on the workspace (`disable_legacy_access = true`), so all data access goes through Unity Catalog. This is required anyway for clusters with no public internet access (the isolated default), which can't reach the legacy built-in metastore.

- **Custom**: Selecting 'custom' allows you to specify your own VPC ID, subnet IDs, security group IDs, and PrivateLink endpoint IDs. This mode is recommended when networking assets are created in different pipelines or pre-assigned by a centralized infrastructure team.
    - **Bring AWS PrivateLink endpoint IDs**: Set `custom_general_access_vpce_id`, `custom_scc_relay_vpce_id`, and (optionally) `custom_service_direct_vpce_id`. SRA will register them with Databricks on your behalf.
    - **Bring already-registered Databricks MWS endpoint IDs**: Set `custom_general_access_mws_vpce_id`, `custom_scc_relay_mws_vpce_id`, and (optionally) `custom_service_direct_mws_vpce_id`. Use this path when the VPC endpoints have already been registered with the Databricks account (e.g., for sharing across multiple workspaces in the same VPC). SRA skips the registration step and wires these IDs straight into the workspace network configuration.

### Core AWS Components

- **Customer-managed VPC**: A [customer-managed VPC](https://docs.databricks.com/administration-guide/cloud-configurations/aws/customer-managed-vpc.html) allows Databricks customers to exercise more control over network configurations to comply with specific cloud security and governance standards required by their organization.

- **S3 Buckets**: Three S3 buckets are created to support the following functionalities:
    - [Workspace Root Bucket](https://docs.databricks.com/en/admin/account-settings-e2/storage.html)
    - [Unity Catalog - Workspace Catalog](https://docs.databricks.com/en/catalogs/create-catalog.html)
    - [Audit Log Delivery Bucket](https://docs.databricks.com/aws/en/admin/account-settings-e2/audit-aws-storage)

- **CloudTrail S3 Data Events**: A dedicated [CloudTrail trail](https://docs.aws.amazon.com/AmazonS3/latest/userguide/cloudtrail-logging-s3-info.html#cloudtrail-object-level-tracking) and log bucket record S3 object-level events (e.g. `GetObject`, `PutObject`, `DeleteObject`) for the workspace root bucket. Logging for the workspace catalog and audit log delivery buckets is opt-in through the *cloudtrail_s3_data_events* variable. The log bucket is encrypted with a dedicated CMK; set *existing_log_bucket_name* to deliver to a bucket you already manage instead.
    - **NOTE**: CloudTrail data events are billed per event. The trail records data events only; management events are left to your existing trails.

- **IAM Roles**: Three IAM roles are created to support the following functionalities:
    - [Classic Compute (EC2) Provisioning](https://docs.databricks.com/en/admin/account-settings-e2/credentials.html)
    - [Data Access for Unity Catalog - Workspace Catalog](https://docs.databricks.com/en/connect/unity-catalog/cloud-storage/storage-credentials.html#step-1-create-an-iam-role)
    - [Audit Log Delivery IAM Role](https://docs.databricks.com/aws/en/admin/account-settings-e2/audit-aws-credentials)

- **AWS VPC Endpoints for S3, STS, and Kinesis**: Using AWS PrivateLink, a VPC endpoint connects a customer's VPC to AWS services without traversing public IP addresses. [S3, STS, and Kinesis endpoints](https://docs.databricks.com/administration-guide/cloud-configurations/aws/privatelink.html#step-5-add-vpc-endpoints-for-other-aws-services-recommended-but-optional) are best practices for enterprise Databricks deployments. Additional endpoints can be configured based on your use case (e.g., Amazon DynamoDB and AWS Glue).
    - **NOTE**: Restrictive VPC endpoint policies have been implemented for S3, STS, and Kinesis. To access additional S3, STS, or Kinesis resources via the classic compute plane, please update these resources accordingly.
    - **NOTE**: These VPC endpoint policies are purpose-built for the bare minimum Databricks classic compute plane connectivity. For additional buckets, please update the S3 endpoint policy. For other resources, please update each endpoint as required.

- **Back-end AWS PrivateLink Connectivity**: AWS PrivateLink provides a private network route from one AWS environment to another. [Back-end PrivateLink](https://docs.databricks.com/administration-guide/cloud-configurations/aws/privatelink.html#overview) is configured so that communication between the customer's classic compute plane and the Databricks control plane does not traverse public IP addresses. This is accomplished through Databricks-specific interface VPC endpoints. Front-end PrivateLink is also available for customers to keep user traffic over the AWS backbone, though front-end PrivateLink is not included in this Terraform template.

- **Service Direct (opt-in)**: A front-end PrivateLink interface VPC endpoint that enables clients to reach the workspace UI/API privately. Service Direct endpoints are commonly shared across workspaces in the same VPC, so SRA does not create one by default. Set `create_service_direct_vpce = true` to have SRA create and register a new Service Direct endpoint for this deployment. In GovCloud, SRA uses the endpoint service for the shard set in `databricks_gov_shard`.

- **Scoped-down IAM Policy for the Databricks cross-account role**: A [cross-account role](https://docs.databricks.com/administration-guide/account-api/iam-role.html) is needed for users, jobs, and other third-party tools to spin up Databricks clusters within the customer's classic compute plane. This role can be scoped down to function only within the classic compute plane's VPC, subnets, and security group.

- **AWS KMS Keys**: Four AWS KMS keys are created to support the following functionalities:
    - [Workspace Storage](https://docs.databricks.com/en/security/keys/customer-managed-keys.html#customer-managed-keys-for-workspace-storage)
    - [Managed Services](https://docs.databricks.com/en/security/keys/customer-managed-keys.html#customer-managed-keys-for-managed-services)
    - [Unity Catalog - Workspace Catalog](https://docs.databricks.com/en/connect/unity-catalog/cloud-storage/manage-external-locations.html#configure-an-encryption-algorithm-on-an-external-location)
    - [CloudTrail Log Files](https://docs.aws.amazon.com/awscloudtrail/latest/userguide/encrypting-cloudtrail-log-files-with-aws-kms.html) (skipped when you bring your own CloudTrail log bucket)

### Core Databricks Components

- **Unity Catalog**: [Unity Catalog](https://docs.databricks.com/data-governance/unity-catalog/index.html) is a unified governance solution for data and AI assets, including files, tables, and machine learning models. It provides granular access controls with centralized policy, auditing, and lineage tracking—all integrated into the Databricks workflow.

- **System Tables Schemas**: [System Tables](https://docs.databricks.com/en/admin/system-tables/index.html) provide visibility into access, compute, Lakeflow, query, serving, and storage logs. These tables can be found within the system catalog in Unity Catalog.

- **Cluster Example**: An example cluster and cluster policy. **NOTE:** This will create a cluster within your Databricks workspace, including the underlying EC2 instance. Set *create_example_cluster* = *false* to skip it.

- **Audit Log Delivery**: Low-latency delivery of Databricks logs to an S3 bucket in your AWS account. [Audit logs](https://docs.databricks.com/aws/en/admin/account-settings/audit-log-delivery) contain two levels of events: workspace-level audit logs with workspace-level events, and account-level audit logs with account-level events. Additionally, you can generate more detailed events by enabling verbose audit logs. 
   - **NOTE**: Audit log delivery can only be configured twice for a single account. It's recommended that once it is configured, you set *audit_log_delivery_exists* = *true* for subsequent runs.

- **Restrictive Network Policy**: [Network policies](https://docs.databricks.com/aws/en/security/network/serverless-network-security/manage-network-policies) provide egress controls for serverless compute. A restrictive network policy is implemented on the workspace, allowing outbound traffic only to required data buckets.

- **Serverless Private Connectivity**: [Private endpoint rules](https://docs.databricks.com/aws/en/security/network/serverless-network-security/pl-to-internal-network) let serverless compute reach resources in your AWS account (e.g. a VPC endpoint service in front of a database, or S3 buckets) over PrivateLink instead of the public network. No rules are created by default — in-region S3 access is already private through the network connectivity configuration's managed gateway endpoints. Add rules with the *serverless_private_endpoint_rules* variable; rules complement the network policy (the policy controls what egress is allowed, the rule provides the private path).
   - **NOTE**: A rule targeting your own VPC endpoint service stays pending until you accept the connection request on the endpoint service in AWS.

- **Private Network Gateway (optional, Private Preview)**: A [private network gateway](https://docs.databricks.com/aws/en/security/network/serverless-network-security/private-network-gateway) lets serverless compute reach resources in your VPC and its connected networks (e.g. on-premises over Direct Connect or VPN) through one Databricks-managed network interface, without a private endpoint rule per resource. Set *enable_private_network_gateway* = *true* and configure *private_network_gateway*. In `SPECIFIC_DESTINATIONS` mode only the listed DNS names are routed through the gateway; in `ALL_TRAFFIC` mode all serverless egress is, and the destinations are added to the network policy instead. Private endpoint rules and the S3/DynamoDB gateway endpoints still take precedence over the gateway. In `ALL_TRAFFIC` mode, setting *allow_all_egress* = *true* switches the network policy's egress from restricted to full access, so destinations need not be listed; egress filtering is then left to your network behind the gateway.
   - In `HYBRID` mode SRA creates the gateway subnet (isolated network only), security group, and cross-account IAM role in the workspace VPC, unless you provide existing ones. In `SERVERLESS` mode SRA creates no AWS resources, so you provide the subnet, security group, and role.
   - **NOTE**: The private preview supports one subnet in one Availability Zone, and only some regions and zones. The zones SRA knows to be supported are listed by AZ ID in *private_network_gateway_supported_az_ids*; the gateway subnet defaults to the first of them, and unsupported zones are rejected at plan time. Changing the subnet, security group, or role replaces the gateway. Not available in GovCloud regions; enabling it there is ignored with a warning.

### Serverless-Only Workspace (optional)

Set `compute_mode = "SERVERLESS"` to deploy a serverless-only workspace instead of the classic customer-managed VPC deployment. Serverless workspaces run entirely on Databricks-managed compute and storage, and this variant creates **no AWS resources at all** — no AWS account or AWS credentials are required. The customer VPC, PrivateLink endpoints, cross-account IAM role, workspace root S3 bucket, workspace customer-managed keys, workspace catalog storage, and S3 audit log delivery are not created. The restrictive network policy, network connectivity configuration, and Unity Catalog metastore resources still apply.

Notes for serverless-only deployments:
- The workspace uses its auto-created workspace catalog backed by Databricks default storage instead of the customer-managed isolated catalog.
- Audit events should be monitored via [system tables](https://docs.databricks.com/en/admin/system-tables/index.html) (see the `system_tables_audit_log` customization) since S3 audit log delivery requires a customer-owned bucket. Off-platform audit log delivery is available with `compute_mode = "HYBRID"`.
- Classic-compute features (the example cluster, enhanced security monitoring, and automatic cluster update) are skipped or not applicable.
- Serverless-only workspaces are not available in GovCloud regions; deployments to `us-gov-west-1` must use `compute_mode = "HYBRID"`.

### Optional Naming Overrides

By default the workspace and Unity Catalog metastore are named from `resource_prefix` and `region`. Two optional tfvars let you override those names without changing `resource_prefix`:

- `workspace_display_name`: Human-readable workspace name shown in the Databricks UI. Defaults to `resource_prefix` when unset.
- `custom_metastore_name`: Name of the Unity Catalog metastore created by this deployment. Defaults to `${var.region}-unity-catalog` when unset. Only used when `metastore_exists = false`.

### Scoped OAuth Tokens

`template.tfvars.example` sets `databricks_oauth_scopes`, so the Databricks providers request an OAuth token limited to the [API scopes](https://docs.databricks.com/aws/en/dev-tools/auth/oauth-m2m) SRA uses, instead of `all-apis`. This works with an unscoped service principal secret: the token is issued with only the requested scopes. Set `databricks_oauth_scopes = null` to request `all-apis`.

> [!WARNING]
> `databricks_oauth_scopes` doesn't work with `databricks auth login`. The SDK rejects provider scopes for CLI login, and Terraform usually reports this as `cannot configure default credentials`. If you authenticate this way, set `databricks_oauth_scopes = null` and request the scopes at login instead:
> ```bash
> databricks auth login --scopes access-management,billing,clusters,networking,provisioning,scim:read,settings,unity-catalog
> ```
> A personal access token ignores `databricks_oauth_scopes`.

| Scope | Used for |
|---|---|
| `access-management` | Workspace permission assignment for `admin_user` |
| `billing` | Audit log delivery. Only needed when `audit_log_delivery_exists = false`. |
| `clusters` | The example cluster. Not needed when `compute_mode = "SERVERLESS"`. |
| `networking` | Network configuration, VPC endpoints, private access settings, network connectivity configuration and private endpoint rules, network policy |
| `provisioning` | Workspace, credentials, storage configuration, customer-managed keys |
| `scim:read` | Looking up `admin_user` |
| `settings` | Account and workspace security settings (legacy features, compliance security profile, enhanced security monitoring, automatic cluster update) |
| `unity-catalog` | Metastore and metastore assignment, workspace catalog, storage credential, external location, grants, default namespace |

To also cap the secret itself, so it can never mint a broader token, bind the same scopes when you create it. Scopes can't be changed after a secret is created, so create a new secret to change them.

```bash
databricks account service-principal-secrets create <service-principal-id> \
  --json '{"scopes": ["access-management", "billing", "clusters", "networking", "provisioning", "scim:read", "settings", "unity-catalog"]}'
```

Notes:
- If the secret is scoped, `databricks_oauth_scopes` must be a subset of its scopes. Requesting a scope the secret doesn't have, including `all-apis` when the variable is `null`, is rejected, and Terraform reports it as `cannot configure default credentials`.
- A call outside the requested scopes fails with `Invalid scope, required scopes: <scope>`. Remove `billing` or `clusters` if your deployment doesn't use them.
- Scopes limit which APIs a token can call. They don't grant permissions, so the service principal still needs its account admin role.
- The provider's `scopes` setting is experimental in the Databricks SDK.

---

## Critical Next Steps

- **Implement a Front-End Mitigation Strategy**:
    - **IP-based ingress restriction**: Restrict workspace access to a set of IPs/CIDRs by setting the `context_based_ingress_ip_acl` variable, which adds allow rules to the workspace [network policy](https://docs.databricks.com/aws/en/security/network/serverless-network-security/manage-network-policies) (context-based ingress). Leave it empty to apply no restriction. **NOTE:** Verify all IPs are correct before enabling to avoid a lockout.
    - [Front-End PrivateLink](https://docs.databricks.com/en/security/network/classic/privatelink.html#step-5-configure-internal-dns-to-redirect-user-requests-to-the-web-application-front-end).

- **Implement Single Sign-On, Multi-Factor Authentication, and SCIM Provisioning**: Most enterprise deployments enable [Single Sign-On (SSO)](https://docs.databricks.com/administration-guide/users-groups/single-sign-on/index.html) and multi-factor authentication (MFA). For user management, we recommend integrating [SCIM (System for Cross-domain Identity Management)](https://docs.databricks.com/dev-tools/api/latest/scim/index.html) with your account console.

---

## Govcloud Deployments

- **Region**: `region` must be set as `us-gov-west-1`.
- **Govcloud Shard**: `databricks_gov_shard` must be either `civilian` or `dod`. For all non-govcloud deployments (commercial regions) `databricks_gov_shard` should remain null.
    - **NOTE**: `dod` is only available to customers with a .mil email address.

---

## Additional Security Recommendations

This section provides additional security recommendations to help maintain a strong security posture. These cannot always be configured in this Terraform script or may be specific to individual customers (e.g., SCIM, SSO, Front-End PrivateLink, etc.).

- **Segment Workspaces for Data Separation**: This approach is particularly useful when teams such as security and marketing require distinct data access.
- **Avoid Storing Production Datasets in Databricks File Store**: The DBFS root is accessible to all users in a workspace. Specify a location on external storage when creating databases in the Hive metastore.
- **Back Up Assets from the Databricks Control Plane**: Use tools such as the Databricks [migration tool](https://github.com/databrickslabs/migrate) or [Terraform exporter](https://registry.terraform.io/providers/databricks/databricks/latest/docs/guides/experimental-exporter).
- **Regularly Restart Databricks Clusters**: Restart clusters periodically to ensure the latest compute resource images are used.
- **Evaluate Your Workflow for Git Repos or CI/CD Needs**: Integrate CI/CD for code scanning, permission control, and sensitive data detection.

---

## Getting Started

1. Clone this repository.
2. Install [Terraform](https://developer.hashicorp.com/terraform/downloads).
3. Decide which compute mode you'd like to use: `HYBRID` (classic customer-managed VPC workspace, with serverless available alongside) or `SERVERLESS` (serverless-only, no AWS resources created). See [Serverless-Only Workspace](#serverless-only-workspace-optional) above. `SERVERLESS` is not available in GovCloud.
4. For `HYBRID`, decide which network configuration you'd like to use: `isolated` or `custom`. See [Network Configuration](#network-configuration) above.
5. Change directory into `tf`.
6. Copy the example tfvars to an environment-specific file, keeping the `.example` untouched as a reference: `cp template.tfvars.example dev.tfvars` (repeat for other environments, e.g. `prod.tfvars`). Fill out your new `dev.tfvars`.
7. Configure the [AWS](https://registry.terraform.io/providers/hashicorp/aws/latest/docs#authentication-and-configuration) and [Databricks](https://registry.terraform.io/providers/databricks/databricks/latest/docs#authentication) provider authentication. To limit the service principal's token to specific API scopes, see [Scoped OAuth Tokens](#scoped-oauth-tokens).
8. (Optional) Use a per-environment [Terraform workspace](https://developer.hashicorp.com/terraform/language/state/workspaces) to keep separate state for each `.tfvars` file: `terraform workspace new dev`.
9. Run `terraform init`.
10. Run `terraform validate`.
11. Run `terraform plan -var-file=dev.tfvars`.
12. Run `terraform apply -var-file=dev.tfvars`.

---

## Network Diagram

![Architecture Diagram](https://github.com/databricks/terraform-databricks-sra/blob/main/aws/img/Isolated%20-%20Network%20Topology.png)