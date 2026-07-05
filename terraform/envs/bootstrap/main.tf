# One-time bootstrap: Terraform remote state (S3 + DynamoDB lock) and the
# shared ECR registry.
#
# Chicken-and-egg note: this stack starts on LOCAL state. Run `terraform init
# && terraform apply` first, then (optionally) migrate its own state into the
# bucket it just created with `terraform init -migrate-state` after
# uncommenting the backend block below.

terraform {
  required_version = ">= 1.5.0"
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.80"
    }
  }

  # Uncomment after the first apply, then: terraform init -migrate-state -backend-config=backend.hcl
  # backend "s3" {
  #   key = "max-weather/bootstrap/terraform.tfstate"
  # }
}

provider "aws" {
  region = var.aws_region

  default_tags {
    tags = {
      Project     = "max-weather"
      Environment = "bootstrap"
      ManagedBy   = "terraform"
    }
  }
}

# --- Terraform state bucket (provider v5 style: split resources, not inline blocks) ---

resource "aws_s3_bucket" "tf_state" {
  bucket = var.state_bucket_name
}

resource "aws_s3_bucket_versioning" "tf_state" {
  bucket = aws_s3_bucket.tf_state.id
  versioning_configuration {
    status = "Enabled"
  }
}

resource "aws_s3_bucket_server_side_encryption_configuration" "tf_state" {
  bucket = aws_s3_bucket.tf_state.id
  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm = "AES256"
    }
  }
}

resource "aws_s3_bucket_public_access_block" "tf_state" {
  bucket                  = aws_s3_bucket.tf_state.id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_dynamodb_table" "tf_lock" {
  name         = var.lock_table_name
  billing_mode = "PAY_PER_REQUEST"
  hash_key     = "LockID"

  attribute {
    name = "LockID"
    type = "S"
  }
}

# --- Shared container registry ---

module "ecr" {
  source = "../../modules/ecr"

  repositories = ["max-weather/weather-api"]
}
