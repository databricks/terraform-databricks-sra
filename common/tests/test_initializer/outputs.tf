output "outputs" {
  value       = local.root_outputs
  description = "Outputs of the cloud root module, read through its configured backend and workspace"

  precondition {
    condition     = length(local.root_outputs) > 0
    error_message = "The cloud root has no outputs in the current workspace (${path.cwd}). Apply the cloud root (terraform apply) before you run the integration tests, and make sure the correct workspace is selected."
  }
}

output "enable_lakebase" {
  value       = var.enable_lakebase
  description = "Whether the Lakebase tests are deployed and run"
}
