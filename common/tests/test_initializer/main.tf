# This is used to fetch the current state workspace. The terraform test framework does not support using the typical
# terraform.workspace to fetch this information.
data "external" "workspace" {
  program     = ["sh", "-c", "echo '{\"name\":\"'$(terraform workspace show)'\"}'"]
  working_dir = path.cwd
}

data "terraform_remote_state" "state" {
  backend = "local"

  config = {
    path = data.external.workspace.result.name == "default" ? "${path.cwd}/terraform.tfstate" : "${path.cwd}/terraform.tfstate.d/${data.external.workspace.result.name}/terraform.tfstate"
  }
}

# Test switch: the test file does not set it, so it can be overridden with `terraform test -var enable_lakebase=false`
# (or TF_VAR_enable_lakebase=false). Values set in a test file's variables block take precedence over -var, so do not
# set it there. Later run blocks read it from run.test_initializer.enable_lakebase.
variable "enable_lakebase" {
  type        = bool
  description = "Deploy and run the Lakebase tests. Set to false in environments where Lakebase is not available."
  default     = true
}
