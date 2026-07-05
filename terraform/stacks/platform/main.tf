# Full AWS platform stack. Both stg and prod instantiate this stack with
# different variables (node sizes, NAT redundancy, domain prefixes) — that is
# the whole difference between environments, which is what keeps them honest.

locals {
  name_prefix  = "${var.project}-${var.environment}"
  cluster_name = "${var.project}-${var.environment}"

  tags = merge({
    Project     = var.project
    Environment = var.environment
    ManagedBy   = "terraform"
  }, var.extra_tags)
}

# ---------------------------------------------------------------------------
# Network + EKS
# ---------------------------------------------------------------------------

module "network" {
  source = "../../modules/network"

  name_prefix        = local.name_prefix
  cluster_name       = local.cluster_name
  vpc_cidr           = var.vpc_cidr
  public_subnets     = var.public_subnets
  private_subnets    = var.private_subnets
  single_nat_gateway = var.single_nat_gateway
  tags               = local.tags
}

module "eks" {
  source = "../../modules/eks"

  cluster_name                 = local.cluster_name
  cluster_version              = var.cluster_version
  vpc_id                       = module.network.vpc_id
  private_subnet_ids           = module.network.private_subnet_ids
  endpoint_public_access       = var.endpoint_public_access
  endpoint_public_access_cidrs = var.endpoint_public_access_cidrs
  node_groups                  = var.node_groups
  tags                         = local.tags
}

# ---------------------------------------------------------------------------
# Bastion — the only path to the PRIVATE EKS API server. All terraform/kubectl
# /helm traffic runs from here over SSM. See README "Deploying to AWS".
# ---------------------------------------------------------------------------

module "bastion" {
  count  = var.enable_bastion ? 1 : 0
  source = "../../modules/bastion"

  name_prefix     = local.name_prefix
  vpc_id          = module.network.vpc_id
  subnet_id       = module.network.private_subnet_ids[0]
  instance_type   = var.bastion_instance_type
  kubectl_version = "${var.cluster_version}.0"
  tags            = local.tags
}

# Let the bastion reach the private API server endpoint.
resource "aws_vpc_security_group_ingress_rule" "eks_api_from_bastion" {
  count = var.enable_bastion ? 1 : 0

  security_group_id            = module.eks.cluster_security_group_id
  referenced_security_group_id = module.bastion[0].security_group_id
  description                  = "HTTPS to the EKS API server from the bastion"
  from_port                    = 443
  to_port                      = 443
  ip_protocol                  = "tcp"
}

# Grant the bastion role cluster-admin via an EKS access entry (API auth mode).
resource "aws_eks_access_entry" "bastion" {
  count = var.enable_bastion ? 1 : 0

  cluster_name  = module.eks.cluster_name
  principal_arn = module.bastion[0].iam_role_arn
  type          = "STANDARD"
}

resource "aws_eks_access_policy_association" "bastion_admin" {
  count = var.enable_bastion ? 1 : 0

  cluster_name  = module.eks.cluster_name
  principal_arn = module.bastion[0].iam_role_arn
  policy_arn    = "arn:aws:iam::aws:policy/AmazonEKSClusterAdminPolicy"

  access_scope {
    type = "cluster"
  }

  depends_on = [aws_eks_access_entry.bastion]
}

# ---------------------------------------------------------------------------
# IRSA roles — pods get scoped IAM roles, nothing rides on the node role
# ---------------------------------------------------------------------------

module "cluster_autoscaler_irsa" {
  source  = "terraform-aws-modules/iam/aws//modules/iam-role-for-service-accounts-eks"
  version = "~> 5.48"

  role_name                        = "${local.name_prefix}-cluster-autoscaler"
  attach_cluster_autoscaler_policy = true
  cluster_autoscaler_cluster_names = [local.cluster_name]

  oidc_providers = {
    main = {
      provider_arn               = module.eks.oidc_provider_arn
      namespace_service_accounts = ["kube-system:cluster-autoscaler"]
    }
  }

  tags = local.tags
}

resource "aws_iam_policy" "fluent_bit" {
  name        = "${local.name_prefix}-fluent-bit-cloudwatch"
  description = "fluent-bit writes application logs to its CloudWatch log group"
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect = "Allow"
      Action = [
        "logs:CreateLogStream",
        "logs:PutLogEvents",
        "logs:DescribeLogStreams",
      ]
      Resource = "${module.observability.app_log_group_arn}:*"
    }]
  })
  tags = local.tags
}

module "fluent_bit_irsa" {
  source  = "terraform-aws-modules/iam/aws//modules/iam-role-for-service-accounts-eks"
  version = "~> 5.48"

  role_name = "${local.name_prefix}-fluent-bit"
  role_policy_arns = {
    cloudwatch = aws_iam_policy.fluent_bit.arn
  }

  oidc_providers = {
    main = {
      provider_arn               = module.eks.oidc_provider_arn
      namespace_service_accounts = ["kube-system:aws-for-fluent-bit"]
    }
  }

  tags = local.tags
}

# ---------------------------------------------------------------------------
# Cluster add-ons
# ---------------------------------------------------------------------------

module "k8s_addons" {
  source = "../../modules/k8s-addons"

  enable_ingress_nginx = true
  ingress_nginx_values = [file("${path.module}/helm-values/ingress-nginx.yaml")]

  enable_metrics_server = true

  enable_cluster_autoscaler = true
  cluster_autoscaler_values = [
    templatefile("${path.module}/helm-values/cluster-autoscaler.yaml.tpl", {
      cluster_name = local.cluster_name
      region       = var.aws_region
      role_arn     = module.cluster_autoscaler_irsa.iam_role_arn
    })
  ]

  enable_fluent_bit = true
  fluent_bit_values = [
    templatefile("${path.module}/helm-values/fluent-bit.yaml.tpl", {
      region         = var.aws_region
      log_group_name = module.observability.app_log_group_name
      role_arn       = module.fluent_bit_irsa.iam_role_arn
    })
  ]

  depends_on = [module.eks]
}

# The internal NLB that ingress-nginx provisions; API Gateway reaches it
# through a VPC Link.
data "aws_lb" "ingress" {
  tags = {
    "kubernetes.io/service-name"                  = "ingress-nginx/ingress-nginx-controller"
    "kubernetes.io/cluster/${local.cluster_name}" = "owned"
  }

  depends_on = [module.k8s_addons]
}

# ---------------------------------------------------------------------------
# OAuth2 (Cognito) + observability + API Gateway
# ---------------------------------------------------------------------------

module "auth_cognito" {
  source = "../../modules/auth-cognito"

  name_prefix   = local.name_prefix
  domain_prefix = var.cognito_domain_prefix
  aws_region    = var.aws_region
  tags          = local.tags
}

module "observability" {
  source = "../../modules/observability"

  project            = var.project
  environment        = var.environment
  log_retention_days = var.log_retention_days
  api_name           = "${local.name_prefix}-api"
  tags               = local.tags
}

module "api_gateway" {
  source = "../../modules/api-gateway"

  name_prefix  = local.name_prefix
  stage_name   = var.environment
  upstream_url = "http://${data.aws_lb.ingress.dns_name}"

  authorizer_type              = "COGNITO_USER_POOLS"
  cognito_user_pool_arns       = [module.auth_cognito.user_pool_arn]
  cognito_authorization_scopes = module.auth_cognito.authorization_scopes

  vpc_link_nlb_arn     = data.aws_lb.ingress.arn
  access_log_group_arn = module.observability.apigw_access_log_group_arn
  tags                 = local.tags
}
