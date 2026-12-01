# Read the outputs of the cloud root (the directory `terraform test` runs from) with `terraform output -json`. This uses
# whatever backend and workspace that root is configured with (local, azurerm, s3, remote/cloud, ...), so the tests do
# not need to know where the state lives. The external data source only accepts a flat JSON object of strings, so the
# nested output JSON is passed through base64.
data "external" "root_outputs" {
  program = ["sh", "-c", <<-EOT
    set -e
    out=$(terraform output -json -no-color)
    printf '{"b64":"%s"}' "$(printf '%s' "$out" | base64 | tr -d '\n')"
  EOT
  ]
  working_dir = path.cwd
}

locals {
  # `terraform output -json` returns { name = { value, type, sensitive } }. Keep only the values, so the shape matches
  # terraform_remote_state's `outputs` attribute.
  root_outputs = { for name, output in jsondecode(base64decode(data.external.root_outputs.result.b64)) : name => output.value }
}

# Test switch: the test file does not set it, so it can be overridden with `terraform test -var enable_lakebase=false`
# (or TF_VAR_enable_lakebase=false). Values set in a test file's variables block take precedence over -var, so do not
# set it there. Later run blocks read it from run.test_initializer.enable_lakebase.
variable "enable_lakebase" {
  type        = bool
  description = "Deploy and run the Lakebase tests. Set to false in environments where Lakebase is not available."
  default     = true
}
