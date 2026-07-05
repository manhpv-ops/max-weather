# Cluster add-ons installed via Helm. The same module serves EKS (stg/prod)
# and kind (local); per-environment behaviour comes in through the *_values
# YAML passed by the calling environment.

resource "helm_release" "ingress_nginx" {
  count = var.enable_ingress_nginx ? 1 : 0

  name             = "ingress-nginx"
  namespace        = "ingress-nginx"
  create_namespace = true
  repository       = "https://kubernetes.github.io/ingress-nginx"
  chart            = "ingress-nginx"
  version          = var.ingress_nginx_version

  values = var.ingress_nginx_values
}

# HPA needs the resource-metrics API; EKS does not ship metrics-server.
resource "helm_release" "metrics_server" {
  count = var.enable_metrics_server ? 1 : 0

  name       = "metrics-server"
  namespace  = "kube-system"
  repository = "https://kubernetes-sigs.github.io/metrics-server"
  chart      = "metrics-server"
  version    = var.metrics_server_version

  values = var.metrics_server_values
}

# Node-level scaling (EKS managed node groups). Not applicable on kind.
resource "helm_release" "cluster_autoscaler" {
  count = var.enable_cluster_autoscaler ? 1 : 0

  name       = "cluster-autoscaler"
  namespace  = "kube-system"
  repository = "https://kubernetes.github.io/autoscaler"
  chart      = "cluster-autoscaler"
  version    = var.cluster_autoscaler_version

  values = var.cluster_autoscaler_values
}

# Ships container logs to CloudWatch Logs (real CloudWatch on AWS, the
# LocalStack CloudWatch endpoint locally).
resource "helm_release" "fluent_bit" {
  count = var.enable_fluent_bit ? 1 : 0

  name       = "aws-for-fluent-bit"
  namespace  = "kube-system"
  repository = "https://aws.github.io/eks-charts"
  chart      = "aws-for-fluent-bit"
  version    = var.fluent_bit_version

  values = var.fluent_bit_values
}
