output "working_dir" {
  value       = local.working_dir
  description = "Working directory of this bundle"
}

output "lakebase_working_dir" {
  value       = local.lakebase_working_dir
  description = "Working directory of the Lakebase test bundle. The bundle is deployed only when enable_lakebase is true."
}
