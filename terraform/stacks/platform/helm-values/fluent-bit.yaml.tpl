serviceAccount:
  create: true
  name: aws-for-fluent-bit
  annotations:
    eks.amazonaws.com/role-arn: ${role_arn}

cloudWatchLogs:
  enabled: true
  region: ${region}
  logGroupName: ${log_group_name}
  logStreamPrefix: "pod-"
  autoCreateGroup: false

firehose:
  enabled: false
kinesis:
  enabled: false
elasticsearch:
  enabled: false
