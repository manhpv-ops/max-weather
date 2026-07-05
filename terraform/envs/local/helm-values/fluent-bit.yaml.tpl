# aws-for-fluent-bit -> CloudWatch Logs.
# Locally the Go `cloudwatch` plugin is used because it accepts a full URL
# endpoint (plain HTTP to LocalStack); the AWS environments use the newer C
# `cloudwatch_logs` plugin (see stacks/platform), which needs no endpoint.
cloudWatchLogs:
  enabled: false

cloudWatch:
  enabled: true
  match: "*"
  region: ${region}
  logGroupName: ${log_group_name}
  logStreamPrefix: "pod-"
  autoCreateGroup: false
  endpoint: ${endpoint}

# Static demo credentials for LocalStack; on EKS this section is replaced by
# an IRSA service-account annotation (see envs/stg).
env:
  - name: AWS_ACCESS_KEY_ID
    value: test
  - name: AWS_SECRET_ACCESS_KEY
    value: test
  - name: AWS_REGION
    value: ${region}

firehose:
  enabled: false
kinesis:
  enabled: false
elasticsearch:
  enabled: false
