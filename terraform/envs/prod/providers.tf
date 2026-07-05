terraform {
  required_version = ">= 1.5.0"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.80"
    }
    helm = {
      source  = "hashicorp/helm"
      version = "~> 2.17"
    }
    kubernetes = {
      source  = "hashicorp/kubernetes"
      version = "~> 2.35"
    }
  }

  # State bucket/lock table are created by envs/bootstrap. Configure with:
  #   terraform init -backend-config=backend.hcl
  # (copy backend.hcl.example; nothing environment-specific is hardcoded here)
  backend "s3" {
    key = "max-weather/prod/terraform.tfstate"
  }
}

provider "aws" {
  region = var.aws_region
  # Credentials come from the environment (AWS_PROFILE / CI role) — never
  # hardcoded, so the same code runs from a laptop or from Jenkins.

  default_tags {
    tags = {
      Project     = "max-weather"
      Environment = "prod"
      ManagedBy   = "terraform"
    }
  }
}

provider "kubernetes" {
  host                   = module.platform.cluster_endpoint
  cluster_ca_certificate = base64decode(module.platform.cluster_certificate_authority_data)

  exec {
    api_version = "client.authentication.k8s.io/v1beta1"
    command     = "aws"
    args        = ["eks", "get-token", "--cluster-name", module.platform.cluster_name, "--region", var.aws_region]
  }
}

provider "helm" {
  kubernetes {
    host                   = module.platform.cluster_endpoint
    cluster_ca_certificate = base64decode(module.platform.cluster_certificate_authority_data)

    exec {
      api_version = "client.authentication.k8s.io/v1beta1"
      command     = "aws"
      args        = ["eks", "get-token", "--cluster-name", module.platform.cluster_name, "--region", var.aws_region]
    }
  }
}
