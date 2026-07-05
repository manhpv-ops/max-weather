# Bastion / ops host for reaching the PRIVATE EKS control-plane endpoint.
#
# Design choices that keep it simple *and* safe:
#   - No public IP, no key pair, no inbound SSH. Access is via AWS Systems
#     Manager Session Manager (`aws ssm start-session`), which is outbound-only
#     over 443 and fully audited in CloudTrail.
#   - Lives in a private subnet; outbound internet (for SSM + package installs)
#     goes through the VPC's existing NAT gateway.
#   - IMDSv2 required, encrypted root volume.
#   - Instance profile carries the permissions `terraform apply` needs. It
#     defaults to AdministratorAccess for a working out-of-the-box runner;
#     scope this down (or have it assume a dedicated deploy role) for real use.

data "aws_ssm_parameter" "al2023_ami" {
  name = "/aws/service/ami-amazon-linux-latest/al2023-ami-kernel-default-x86_64"
}

# --- IAM: instance role -----------------------------------------------------

data "aws_iam_policy_document" "assume" {
  statement {
    actions = ["sts:AssumeRole"]
    principals {
      type        = "Service"
      identifiers = ["ec2.amazonaws.com"]
    }
  }
}

resource "aws_iam_role" "this" {
  name               = "${var.name_prefix}-bastion"
  assume_role_policy = data.aws_iam_policy_document.assume.json
  tags               = var.tags
}

# Required for Session Manager connectivity.
resource "aws_iam_role_policy_attachment" "ssm_core" {
  role       = aws_iam_role.this.name
  policy_arn = "arn:aws:iam::aws:policy/AmazonSSMManagedInstanceCore"
}

# Permissions the box needs to run `terraform apply` and kubectl/helm.
resource "aws_iam_role_policy_attachment" "runner" {
  for_each   = toset(var.instance_policy_arns)
  role       = aws_iam_role.this.name
  policy_arn = each.value
}

resource "aws_iam_instance_profile" "this" {
  name = "${var.name_prefix}-bastion"
  role = aws_iam_role.this.name
  tags = var.tags
}

# --- Network: egress-only security group ------------------------------------

resource "aws_security_group" "this" {
  name        = "${var.name_prefix}-bastion"
  description = "Bastion ops host — egress only, SSM-managed (no inbound)"
  vpc_id      = var.vpc_id
  tags        = merge(var.tags, { Name = "${var.name_prefix}-bastion" })
}

resource "aws_vpc_security_group_egress_rule" "all" {
  security_group_id = aws_security_group.this.id
  description       = "Outbound to SSM endpoints, package mirrors, EKS API"
  ip_protocol       = "-1"
  cidr_ipv4         = "0.0.0.0/0"
}

# --- Instance ---------------------------------------------------------------

resource "aws_instance" "this" {
  ami                    = data.aws_ssm_parameter.al2023_ami.value
  instance_type          = var.instance_type
  subnet_id              = var.subnet_id
  iam_instance_profile   = aws_iam_instance_profile.this.name
  vpc_security_group_ids = [aws_security_group.this.id]

  # Private only — reachable via SSM, never a public IP.
  associate_public_ip_address = false

  monitoring = true

  metadata_options {
    http_tokens   = "required" # IMDSv2 only
    http_endpoint = "enabled"
  }

  root_block_device {
    volume_size = 20
    volume_type = "gp3"
    encrypted   = true
  }

  user_data = <<-EOF
    #!/bin/bash
    set -euxo pipefail
    dnf install -y git jq unzip tar

    # AWS CLI v2
    curl -fsSL "https://awscli.amazonaws.com/awscli-exe-linux-x86_64.zip" -o /tmp/awscliv2.zip
    unzip -q /tmp/awscliv2.zip -d /tmp && /tmp/aws/install --update

    # kubectl (pinned to the cluster's minor version)
    curl -fsSL -o /usr/local/bin/kubectl "https://dl.k8s.io/release/v${var.kubectl_version}/bin/linux/amd64/kubectl"
    chmod +x /usr/local/bin/kubectl

    # helm
    curl -fsSL https://raw.githubusercontent.com/helm/helm/main/scripts/get-helm-3 | bash

    # terraform
    curl -fsSL -o /tmp/tf.zip "https://releases.hashicorp.com/terraform/${var.terraform_version}/terraform_${var.terraform_version}_linux_amd64.zip"
    unzip -q /tmp/tf.zip -d /usr/local/bin/
  EOF

  tags = merge(var.tags, { Name = "${var.name_prefix}-bastion" })

  lifecycle {
    # AMI id changes as Amazon publishes new AL2023 releases; don't churn the
    # instance on every apply just for that.
    ignore_changes = [ami]
  }
}
