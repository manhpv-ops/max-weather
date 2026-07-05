autoDiscovery:
  clusterName: ${cluster_name}
awsRegion: ${region}

rbac:
  create: true
  serviceAccount:
    create: true
    name: cluster-autoscaler
    annotations:
      eks.amazonaws.com/role-arn: ${role_arn}

extraArgs:
  balance-similar-node-groups: true
  skip-nodes-with-local-storage: false
  expander: least-waste

resources:
  requests:
    cpu: 50m
    memory: 128Mi
