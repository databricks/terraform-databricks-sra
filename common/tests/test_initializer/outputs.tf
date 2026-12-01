output "outputs" {
  value = data.terraform_remote_state.state.outputs
}

output "enable_lakebase" {
  value       = var.enable_lakebase
  description = "Whether the Lakebase tests are deployed and run"
}
