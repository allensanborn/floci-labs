terraform {
  required_providers {
    aws  = { source = "hashicorp/aws", version = "~> 6.0" }
    http = { source = "hashicorp/http", version = "~> 3.4" }
  }
}

variable "endpoint" {
  description = "Floci endpoint"
  type        = string
  default     = "http://localhost:4566"
}

variable "admin_policy" {
  description = "Add the blog's admin policy (TinyTodo's commented-out policy 4)"
  type        = bool
  default     = false
}

variable "user_password" {
  description = "Password for every Cognito test user. A local-emulator test value."
  type        = string
  default     = "testtest"
}

provider "aws" {
  region                      = "us-east-1"
  access_key                  = "test"
  secret_key                  = "test"
  skip_credentials_validation = true
  skip_metadata_api_check     = true
  skip_requesting_account_id  = true

  endpoints {
    cognitoidp          = var.endpoint
    verifiedpermissions = var.endpoint
  }
}

locals {
  # Pinned so run.sh's expected decisions stay true.
  tinytodo_ref = "99280344d5500be00940102033053cfdaee29a86"
  tinytodo_raw = "https://raw.githubusercontent.com/cedar-policy/cedar-examples/${local.tinytodo_ref}/tinytodo"
}
