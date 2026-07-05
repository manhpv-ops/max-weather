module "platform" {
  source = "../../stacks/platform"

  project     = "max-weather"
  environment = "stg"
  aws_region  = var.aws_region

  vpc_cidr           = var.vpc_cidr
  public_subnets     = var.public_subnets
  private_subnets    = var.private_subnets
  single_nat_gateway = true # cost-optimised in staging

  cluster_version = var.cluster_version
  # Staging: private control-plane endpoint only. The Kubernetes API server is
  # reachable solely from inside the VPC, so Terraform/Jenkins must run in-VPC
  # (VPN, bastion, or in-cluster agent). This is unrelated to the public app,
  # which is served through API Gateway either way.
  endpoint_public_access = false
  node_groups            = var.node_groups

  enable_bastion = true

  cognito_domain_prefix = var.cognito_domain_prefix
  log_retention_days    = 14
}
