variable "databricks_host" {
  type        = string
  description = "Host to use for testing"
}

variable "environment" {
  type        = map(string)
  description = "Environment variable map for all bundle commands"
}

variable "enable_lakebase" {
  type        = bool
  description = "Deploy the Lakebase test bundle (lakebase_bundle). Set to false in environments where Lakebase is not available."
  default     = true
}
