module "platform" {
  source = "../../stacks/platform"

  project     = "max-weather"
  environment = "prod"
  aws_region  = var.aws_region

  vpc_cidr           = var.vpc_cidr
  public_subnets     = var.public_subnets
  private_subnets    = var.private_subnets
  single_nat_gateway = false # one NAT gateway per AZ — no single point of failure

  cluster_version = var.cluster_version
  # Production: private control-plane endpoint only. The Kubernetes API server
  # is never exposed to the internet — all `terraform apply` and kubectl/helm
  # traffic goes through the bastion (SSM), which lives in the VPC. The public
  # application is unaffected: it is served through API Gateway → VPC Link →
  # internal NLB regardless of this setting.
  endpoint_public_access = false
  node_groups            = var.node_groups

  enable_bastion = true

  cognito_domain_prefix = var.cognito_domain_prefix
  log_retention_days    = 90
}
