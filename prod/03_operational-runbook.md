# prod-peecko: Operational Runbook

**Purpose:** Daily operational procedures, troubleshooting, and incident response  
**Audience:** DevOps Engineers, System Administrators, On-call Support  
**Last Updated:** April 2026  
**Region:** eu-west-1  

---

## Table of Contents

1. [Quick Start](#quick-start)
2. [Daily Operations](#daily-operations)
3. [Deployment Procedures](#deployment-procedures)
4. [Troubleshooting](#troubleshooting)
5. [Incident Response](#incident-response)
6. [Database Management](#database-management)
7. [Scaling Procedures](#scaling-procedures)
8. [Backup & Recovery](#backup--recovery)
9. [Monitoring & Alerts](#monitoring--alerts)
10. [Maintenance Windows](#maintenance-windows)

---

## Quick Start

### Environment Setup
```bash
# Set up shell variables (add to ~/.bashrc or ~/.zshrc)
export AWS_REGION=eu-west-1
export AWS_PROFILE=default
export RESOURCE_PREFIX=prod-peecko
export STATE_FILE=/tmp/prod-peecko-state.json

# Source environment
source ~/.bashrc

# Verify connectivity
aws sts get-caller-identity --region $AWS_REGION
```

### Quick Health Check (Do This Every Morning)
```bash
#!/bin/bash
# daily-healthcheck.sh

echo "=== Daily Health Check ==="

# Check VPC and networking
echo "1. Checking VPC Status..."
aws ec2 describe-vpcs \
  --filters "Name=tag:Name,Values=prod-peecko-vpc" \
  --region $AWS_REGION \
  --query 'Vpcs[0].State' \
  --output text

# Check EC2 instances
echo "2. Checking EC2 Instances..."
aws ec2 describe-instances \
  --filters "Name=tag:aws:autoscaling:groupName,Values=prod-peecko-api-asg" \
  --region $AWS_REGION \
  --query 'Reservations[*].Instances[*].[InstanceId,InstanceType,InstanceState.Name,LaunchTime]' \
  --output table

# Check RDS
echo "3. Checking RDS Database..."
aws rds describe-db-instances \
  --db-instance-identifier prod-peecko-postgres-primary \
  --region $AWS_REGION \
  --query 'DBInstances[0].[DBInstanceStatus,DBInstanceClass,StorageType,AllocatedStorage]' \
  --output table

# Check ALB
echo "4. Checking Load Balancer..."
aws elbv2 describe-load-balancers \
  --names prod-peecko-alb \
  --region $AWS_REGION \
  --query 'LoadBalancers[0].[LoadBalancerName,State.Code]' \
  --output table

# Check target health
echo "5. Checking Target Health..."
TARGET_GROUP=$(aws elbv2 describe-target-groups \
  --names prod-peecko-api-tg \
  --region $AWS_REGION \
  --query 'TargetGroups[0].TargetGroupArn' \
  --output text)

aws elbv2 describe-target-health \
  --target-group-arn $TARGET_GROUP \
  --region $AWS_REGION \
  --output table

# Check CloudWatch alarms
echo "6. Checking CloudWatch Alarms..."
aws cloudwatch describe-alarms \
  --alarm-name-prefix prod-peecko \
  --region $AWS_REGION \
  --query 'MetricAlarms[*].[AlarmName,StateValue]' \
  --output table

echo ""
echo "=== Health Check Complete ==="
```

---

## Daily Operations

### Check Metrics Dashboard
```bash
# Open CloudWatch dashboard
# https://eu-west-1.console.aws.amazon.com/cloudwatch/home?region=eu-west-1#dashboards:name=prod-peecko-api-dashboard

# Or fetch metrics via CLI
aws cloudwatch get-metric-statistics \
  --namespace AWS/EC2 \
  --metric-name CPUUtilization \
  --dimensions Name=AutoScalingGroupName,Value=prod-peecko-api-asg \
  --start-time "$(date -u -d '1 hour ago' +%Y-%m-%dT%H:%M:%S)" \
  --end-time "$(date -u +%Y-%m-%dT%H:%M:%S)" \
  --period 300 \
  --statistics Average,Maximum \
  --region $AWS_REGION \
  --output table
```

### Monitor Logs
```bash
# Tail API logs in real-time
aws logs tail /aws/ec2/prod-peecko-api --follow --region $AWS_REGION

# Search for errors in last 1 hour
aws logs filter-log-events \
  --log-group-name /aws/ec2/prod-peecko-api \
  --filter-pattern "ERROR" \
  --start-time "$(date -d '1 hour ago' +%s)000" \
  --region $AWS_REGION \
  --output table
```

### Check API Endpoint
```bash
# Get ALB DNS name
ALB_DNS=$(aws elbv2 describe-load-balancers \
  --names prod-peecko-alb \
  --region $AWS_REGION \
  --query 'LoadBalancers[0].DNSName' \
  --output text)

# Test health endpoint
curl -I "http://$ALB_DNS/health"

# Get response time
curl -w "Response Time: %{time_total}s\n" "http://$ALB_DNS/health"
```

---

## Deployment Procedures

### Pre-Deployment Checklist
- [ ] Code review completed
- [ ] Tests passing locally
- [ ] JAR built and tested
- [ ] Database migrations prepared (if needed)
- [ ] Rollback plan documented
- [ ] On-call engineer notified
- [ ] Maintenance window scheduled (if needed)

### Zero-Downtime Deployment (Recommended)

```bash
#!/bin/bash
# zero-downtime-deploy.sh

JAR_PATH="$1"  # Path to new JAR file

if [ -z "$JAR_PATH" ]; then
    echo "Usage: ./zero-downtime-deploy.sh /path/to/api.jar"
    exit 1
fi

RESOURCE_PREFIX="prod-peecko"
AWS_REGION="eu-west-1"

echo "=== Zero-Downtime Deployment ==="
echo "JAR: $JAR_PATH"

# Step 1: Upload new JAR to S3
echo "Step 1: Uploading JAR to S3..."
ARTIFACT_BUCKET="$RESOURCE_PREFIX-artifacts-$(aws sts get-caller-identity --query Account --output text)"
aws s3 cp "$JAR_PATH" "s3://$ARTIFACT_BUCKET/api-new.jar" --region $AWS_REGION

# Step 2: Update launch template with new AMI/version
# This would typically involve:
# a) Create new AMI with updated JAR
# b) Create new launch template version
# c) Update ASG to use new launch template

echo "Step 2: Creating new launch template version..."
# (Implementation depends on your build process)

# Step 3: Begin rolling update
echo "Step 3: Starting rolling update of ASG..."
ASG_NAME="$RESOURCE_PREFIX-api-asg"

# Get current desired capacity
DESIRED_CAPACITY=$(aws autoscaling describe-auto-scaling-groups \
  --auto-scaling-group-names $ASG_NAME \
  --region $AWS_REGION \
  --query 'AutoScalingGroups[0].DesiredCapacity' \
  --output text)

echo "Current desired capacity: $DESIRED_CAPACITY"

# Perform rolling update (AWS will gradually replace instances)
aws autoscaling update-auto-scaling-group \
  --auto-scaling-group-name $ASG_NAME \
  --min-size $DESIRED_CAPACITY \
  --desired-capacity $DESIRED_CAPACITY \
  --region $AWS_REGION

echo "Rolling update started..."

# Step 4: Monitor rollout
echo "Step 4: Monitoring deployment..."
for i in {1..30}; do
    HEALTHY=$(aws elbv2 describe-target-health \
      --target-group-arn "$(aws elbv2 describe-target-groups --names $RESOURCE_PREFIX-api-tg --region $AWS_REGION --query 'TargetGroups[0].TargetGroupArn' --output text)" \
      --region $AWS_REGION \
      --query 'length(TargetHealthDescriptions[?TargetHealth.State==`healthy`])' \
      --output text)
    
    echo "Healthy targets: $HEALTHY/$DESIRED_CAPACITY"
    
    if [ "$HEALTHY" = "$DESIRED_CAPACITY" ]; then
        echo "Deployment successful!"
        break
    fi
    
    sleep 10
done

# Step 5: Smoke tests
echo "Step 5: Running smoke tests..."
ALB_DNS=$(aws elbv2 describe-load-balancers \
  --names $RESOURCE_PREFIX-alb \
  --region $AWS_REGION \
  --query 'LoadBalancers[0].DNSName' \
  --output text)

# Replace with your actual health check endpoint
HTTP_CODE=$(curl -s -o /dev/null -w "%{http_code}" "http://$ALB_DNS/health")

if [ "$HTTP_CODE" = "200" ]; then
    echo "✓ Smoke tests passed"
    echo "=== Deployment Complete ==="
else
    echo "✗ Smoke tests failed (HTTP $HTTP_CODE)"
    echo "Initiating rollback..."
    # Rollback procedures
fi
```

### Manual Deployment to Running Instance

```bash
# Get instance ID
INSTANCE_ID=$(aws ec2 describe-instances \
  --filters "Name=tag:aws:autoscaling:groupName,Values=prod-peecko-api-asg" \
            "Name=instance-state-name,Values=running" \
  --region $AWS_REGION \
  --query 'Reservations[0].Instances[0].InstanceId' \
  --output text)

# Connect using Systems Manager Session Manager
aws ssm start-session --target $INSTANCE_ID --region $AWS_REGION

# Once connected to instance:
cd /opt/api
sudo systemctl stop peecko-api

# Download new JAR from S3
aws s3 cp s3://prod-peecko-artifacts-<ACCOUNT>/api.jar ./api.jar

# Verify JAR
java -jar api.jar --version

# Start application
sudo systemctl start peecko-api

# Check logs
sudo systemctl status peecko-api
tail -f /var/log/peecko-api.log
```

---

## Troubleshooting

### Instance Not Becoming Healthy

**Symptoms:** Target group shows instances as unhealthy  
**Root Causes:** Security group, application crash, health check timeout

```bash
# 1. Check instance security group
INSTANCE_ID="i-xxx"
SG_ID=$(aws ec2 describe-instances \
  --instance-ids $INSTANCE_ID \
  --region $AWS_REGION \
  --query 'Reservations[0].Instances[0].SecurityGroups[0].GroupId' \
  --output text)

aws ec2 describe-security-groups \
  --group-ids $SG_ID \
  --region $AWS_REGION \
  --query 'SecurityGroups[0].IpPermissions' \
  --output table

# 2. Connect to instance and test health endpoint locally
aws ssm start-session --target $INSTANCE_ID --region $AWS_REGION

# Inside instance:
curl -v http://localhost:8080/health
systemctl status peecko-api
journalctl -u peecko-api -n 50

# 3. Check Nginx
nginx -t
ps aux | grep nginx
curl -v http://localhost:9000  # Your Java app port

# 4. Check Java process
ps aux | grep java
jps -l  # List Java processes
```

### High CPU Usage

**Symptoms:** CPU utilization >80%  

```bash
# 1. Check CloudWatch metrics
aws cloudwatch get-metric-statistics \
  --namespace AWS/EC2 \
  --metric-name CPUUtilization \
  --dimensions Name=AutoScalingGroupName,Value=prod-peecko-api-asg \
  --start-time "$(date -u -d '1 hour ago' +%Y-%m-%dT%H:%M:%S)" \
  --end-time "$(date -u +%Y-%m-%dT%H:%M:%S)" \
  --period 60 \
  --statistics Maximum \
  --region $AWS_REGION

# 2. SSH to instance and check process
aws ssm start-session --target <INSTANCE_ID> --region $AWS_REGION

# Inside instance:
top -n 1 | head -20
ps aux --sort=-%cpu | head -10
free -h

# 3. Check Java thread count
jcmd <PID> Thread.print | grep "tid" | wc -l

# 4. Monitor in real-time
watch -n 1 'ps aux | grep java'
```

### Database Connection Pool Exhaustion

**Symptoms:** "Too many connections" errors in logs  

```bash
# 1. Check active connections
aws rds describe-db-instances \
  --db-instance-identifier prod-peecko-postgres-primary \
  --region $AWS_REGION \
  --query 'DBInstances[0].[DBInstanceStatus,StorageEncrypted]'

# 2. Connect to database (from instance in same VPC)
aws ssm start-session --target <INSTANCE_ID> --region $AWS_REGION

# Inside instance:
psql -h <RDS_ENDPOINT> -U postgres -d peecko_db -c "SELECT count(*) FROM pg_stat_activity;"

# 3. Check for idle connections
psql -h <RDS_ENDPOINT> -U postgres -d peecko_db -c "SELECT usename, state, count(*) FROM pg_stat_activity GROUP BY usename, state;"

# 4. Increase DB parameter group setting (if needed)
# Connect via RDS console or modify parameter group
# max_connections = 200 (increase from default 100)
```

### Application Not Connecting to Database

**Symptoms:** Database connection errors in logs  

```bash
# 1. Get database endpoint
RDS_ENDPOINT=$(aws rds describe-db-instances \
  --db-instance-identifier prod-peecko-postgres-primary \
  --region $AWS_REGION \
  --query 'DBInstances[0].Endpoint.Address' \
  --output text)

# 2. Check security group allows connection
DB_SG=$(aws rds describe-db-instances \
  --db-instance-identifier prod-peecko-postgres-primary \
  --region $AWS_REGION \
  --query 'DBInstances[0].VpcSecurityGroups[0].VpcSecurityGroupId' \
  --output text)

aws ec2 describe-security-groups \
  --group-ids $DB_SG \
  --region $AWS_REGION \
  --query 'SecurityGroups[0].IpPermissions' \
  --output table

# 3. Test connectivity from EC2 instance
aws ssm start-session --target <INSTANCE_ID> --region $AWS_REGION

# Inside instance:
nc -zv <RDS_ENDPOINT> 5432
psql -h <RDS_ENDPOINT> -U postgres -d peecko_db -c "SELECT 1"

# 4. Check Secrets Manager has correct password
aws secretsmanager get-secret-value \
  --secret-id prod-peecko/postgres/master-password \
  --region $AWS_REGION \
  --query 'SecretString' \
  --output text
```

### Slow API Response Times

**Symptoms:** API latency >500ms  

```bash
# 1. Check ALB response times
aws cloudwatch get-metric-statistics \
  --namespace AWS/ApplicationELB \
  --metric-name TargetResponseTime \
  --dimensions Name=LoadBalancer,Value=app/prod-peecko-alb/xxx \
  --start-time "$(date -u -d '1 hour ago' +%Y-%m-%dT%H:%M:%S)" \
  --end-time "$(date -u +%Y-%m-%dT%H:%M:%S)" \
  --period 60 \
  --statistics Average,Maximum \
  --region $AWS_REGION

# 2. Check RDS query performance
aws ssm start-session --target <INSTANCE_ID> --region $AWS_REGION

# Inside instance:
psql -h <RDS_ENDPOINT> -U postgres -d peecko_db -c "SELECT query, mean_exec_time, calls FROM pg_stat_statements ORDER BY mean_exec_time DESC LIMIT 10;"

# 3. Check for slow queries in logs
aws logs filter-log-events \
  --log-group-name /aws/ec2/prod-peecko-api \
  --filter-pattern "[time, request_id, ... ] execution_time > 1000" \
  --region $AWS_REGION

# 4. Monitor real-time from instance
tail -f /var/log/peecko-api.log | grep -i duration
```

---

## Incident Response

### Critical Incident: Application Down

**Detection:** Monitoring alert, Error rate >50%, Targets unhealthy  

**Response Steps:**

```bash
#!/bin/bash
# incident-response-app-down.sh

echo "=== INCIDENT: Application Down ==="
echo "Timestamp: $(date)"

# 1. Assess situation
echo "Step 1: Assessing situation..."

RESOURCE_PREFIX="prod-peecko"
AWS_REGION="eu-west-1"

# Get ASG status
aws autoscaling describe-auto-scaling-groups \
  --auto-scaling-group-names $RESOURCE_PREFIX-api-asg \
  --region $AWS_REGION \
  --output table

# Get target health
TARGET_GROUP_ARN=$(aws elbv2 describe-target-groups \
  --names $RESOURCE_PREFIX-api-tg \
  --region $AWS_REGION \
  --query 'TargetGroups[0].TargetGroupArn' \
  --output text)

aws elbv2 describe-target-health \
  --target-group-arn $TARGET_GROUP_ARN \
  --region $AWS_REGION \
  --output table

# 2. Check recent logs for errors
echo "Step 2: Analyzing recent logs..."
aws logs tail /aws/ec2/$RESOURCE_PREFIX-api --lines 100 --region $AWS_REGION

# 3. Isolate issue (app vs infra)
INSTANCE_ID=$(aws ec2 describe-instances \
  --filters "Name=tag:aws:autoscaling:groupName,Values=$RESOURCE_PREFIX-api-asg" \
            "Name=instance-state-name,Values=running" \
  --region $AWS_REGION \
  --query 'Reservations[0].Instances[0].InstanceId' \
  --output text)

echo "Connecting to instance $INSTANCE_ID..."
aws ssm start-session --target $INSTANCE_ID --region $AWS_REGION

# Inside instance:
# systemctl status peecko-api
# journalctl -u peecko-api -n 100
# curl http://localhost:8080/health

# 4. Decide on remediation
# Option A: Restart application
# sudo systemctl restart peecko-api

# Option B: Restart instance (via ASG)
# aws autoscaling terminate-instance-in-auto-scaling-group \
#   --instance-id $INSTANCE_ID \
#   --should-decrement-desired-capacity false \
#   --region $AWS_REGION

# Option C: Rollback deployment (if recent deploy)
# See "Rollback Procedure" below

# 5. Monitor recovery
echo "Step 5: Monitoring recovery..."
for i in {1..60}; do
    HEALTHY=$(aws elbv2 describe-target-health \
      --target-group-arn $TARGET_GROUP_ARN \
      --region $AWS_REGION \
      --query 'length(TargetHealthDescriptions[?TargetHealth.State==`healthy`])' \
      --output text)
    
    echo "Healthy targets: $HEALTHY at $(date)"
    
    if [ "$HEALTHY" -gt 0 ]; then
        echo "Recovery successful!"
        break
    fi
    
    sleep 5
done

echo "=== Incident Response Complete ==="
```

### Critical Incident: Database Down

```bash
# 1. Check RDS status
aws rds describe-db-instances \
  --db-instance-identifier prod-peecko-postgres-primary \
  --region $AWS_REGION \
  --query 'DBInstances[0].DBInstanceStatus' \
  --output text

# 2. If Multi-AZ is enabled, failover should be automatic
# Monitor the failover
aws rds describe-db-instances \
  --db-instance-identifier prod-peecko-postgres-primary \
  --region $AWS_REGION \
  --query 'DBInstances[0].[DBInstanceStatus,MultiAZ]' \
  --output table

# 3. If multi-AZ failover not enabled (old setup):
# Manual failover to standby (causes ~1-2 min downtime)
aws rds reboot-db-instance \
  --db-instance-identifier prod-peecko-postgres-primary \
  --region $AWS_REGION

# 4. Restore from snapshot (if database corruption)
aws rds describe-db-snapshots \
  --db-instance-identifier prod-peecko-postgres-primary \
  --region $AWS_REGION \
  --query 'DBSnapshots[0].[DBSnapshotIdentifier,SnapshotCreateTime]' \
  --output table

# Restore to new instance, then promote
aws rds restore-db-instance-from-db-snapshot \
  --db-instance-identifier prod-peecko-postgres-restored \
  --db-snapshot-identifier <SNAPSHOT_ID> \
  --region $AWS_REGION
```

### Security Incident: Unauthorized Access Attempt

```bash
# 1. Check CloudTrail logs
aws cloudtrail lookup-events \
  --lookup-attributes AttributeKey=ResourceName,AttributeValue=prod-peecko-postgres-primary \
  --max-results 50 \
  --region $AWS_REGION

# 2. Check VPC Flow Logs for suspicious traffic
aws ec2 describe-flow-logs \
  --filter Name=resource-id,Values=<VPC_ID> \
  --region $AWS_REGION

# 3. Revoke compromised credentials
aws secretsmanager rotate-secret \
  --secret-id prod-peecko/postgres/master-password \
  --rotation-rules AutomaticallyAfterDays=30 \
  --region $AWS_REGION

# 4. Review and update security groups
aws ec2 describe-security-groups \
  --region $AWS_REGION \
  --query 'SecurityGroups[?Tags[?Key==`Name`].Value[0]==`prod-peecko-*`]' \
  --output table

# 5. Check for unauthorized IAM activity
aws iam get-account-summary --region $AWS_REGION
```

### Rollback Procedure

```bash
#!/bin/bash
# rollback-deployment.sh

RESOURCE_PREFIX="prod-peecko"
AWS_REGION="eu-west-1"

echo "=== Deployment Rollback ==="

# If last deployment within last 30 minutes, rollback to previous launch template version
ASG_NAME="$RESOURCE_PREFIX-api-asg"

# Get previous launch template version
CURRENT_VERSION=$(aws ec2 describe-launch-template \
  --launch-template-name $RESOURCE_PREFIX-api-template \
  --region $AWS_REGION \
  --query 'LaunchTemplate.LatestVersionNumber' \
  --output text)

PREVIOUS_VERSION=$((CURRENT_VERSION - 1))

echo "Current version: $CURRENT_VERSION"
echo "Rollback to version: $PREVIOUS_VERSION"

# Update ASG to use previous version
aws autoscaling update-auto-scaling-group \
  --auto-scaling-group-name $ASG_NAME \
  --launch-template "{LaunchTemplateName=$RESOURCE_PREFIX-api-template,Version=$PREVIOUS_VERSION}" \
  --region $AWS_REGION

# Terminate instances to force rollback
INSTANCE_IDS=$(aws ec2 describe-instances \
  --filters "Name=tag:aws:autoscaling:groupName,Values=$ASG_NAME" \
            "Name=instance-state-name,Values=running" \
  --region $AWS_REGION \
  --query 'Reservations[*].Instances[*].InstanceId' \
  --output text)

for ID in $INSTANCE_IDS; do
    aws ec2 terminate-instances --instance-ids $ID --region $AWS_REGION
done

echo "Rollback initiated. ASG will launch new instances with previous version."
echo "Monitor: aws elbv2 describe-target-health --target-group-arn <TG_ARN>"
```

---

## Database Management

### Create Manual Backup
```bash
# Create snapshot
SNAPSHOT_ID="prod-peecko-postgres-backup-$(date +%Y%m%d-%H%M%S)"

aws rds create-db-snapshot \
  --db-instance-identifier prod-peecko-postgres-primary \
  --db-snapshot-identifier $SNAPSHOT_ID \
  --region $AWS_REGION

echo "Snapshot created: $SNAPSHOT_ID"

# Monitor progress
watch -n 5 'aws rds describe-db-snapshots \
  --db-snapshot-identifier '$SNAPSHOT_ID' \
  --region eu-west-1 \
  --query "DBSnapshots[0].[Status,PercentProgress]" \
  --output text'
```

### Export Database to S3 (for archival)
```bash
# Export RDS snapshot to S3
aws rds start-export-task \
  --export-task-identifier prod-peecko-export-$(date +%Y%m%d) \
  --source-arn arn:aws:rds:eu-west-1:<ACCOUNT>:snapshot:prod-peecko-postgres-backup-20240417 \
  --s3-bucket-name prod-peecko-artifacts-<ACCOUNT> \
  --s3-prefix database-exports/ \
  --iam-role-arn arn:aws:iam::<ACCOUNT>:role/rds-export-role \
  --region $AWS_REGION
```

### Restore Database to New Instance
```bash
# Restore to new instance for testing
aws rds restore-db-instance-from-db-snapshot \
  --db-instance-identifier prod-peecko-postgres-test \
  --db-snapshot-identifier prod-peecko-postgres-backup-20240417 \
  --db-instance-class db.t3.small \
  --region $AWS_REGION

# After testing, delete test instance
aws rds delete-db-instance \
  --db-instance-identifier prod-peecko-postgres-test \
  --skip-final-snapshot \
  --region $AWS_REGION
```

### Database Maintenance

```bash
# Upgrade PostgreSQL minor version
aws rds modify-db-instance \
  --db-instance-identifier prod-peecko-postgres-primary \
  --db-parameter-group-name default.postgres15 \
  --apply-immediately \
  --region $AWS_REGION

# Change maintenance window
aws rds modify-db-instance \
  --db-instance-identifier prod-peecko-postgres-primary \
  --preferred-maintenance-window "sun:04:00-sun:05:00" \
  --region $AWS_REGION

# Monitor slow queries
aws cloudwatch get-metric-statistics \
  --namespace AWS/RDS \
  --metric-name CPUUtilization \
  --dimensions Name=DBInstanceIdentifier,Value=prod-peecko-postgres-primary \
  --start-time "$(date -u -d '24 hours ago' +%Y-%m-%dT%H:%M:%S)" \
  --end-time "$(date -u +%Y-%m-%dT%H:%M:%S)" \
  --period 3600 \
  --statistics Average,Maximum \
  --region $AWS_REGION
```

---

## Scaling Procedures

### Horizontal Scaling: Add More Instances

```bash
# Current status
aws autoscaling describe-auto-scaling-groups \
  --auto-scaling-group-names prod-peecko-api-asg \
  --region $AWS_REGION \
  --query 'AutoScalingGroups[0].[DesiredCapacity,MinSize,MaxSize,Instances[].InstanceId]'

# Increase desired capacity (will trigger launch of new instances)
aws autoscaling update-auto-scaling-group \
  --auto-scaling-group-name prod-peecko-api-asg \
  --desired-capacity 3 \
  --region $AWS_REGION

# Monitor launch
watch -n 5 'aws autoscaling describe-auto-scaling-groups \
  --auto-scaling-group-names prod-peecko-api-asg \
  --region eu-west-1 \
  --query "AutoScalingGroups[0].Instances[*].[InstanceId,LifecycleState]" \
  --output table'
```

### Vertical Scaling: Upgrade Instance Type

```bash
# Edit launch template to use larger instance
aws ec2 create-launch-template-version \
  --launch-template-id lt-0123456789abcdef0 \
  --source-version 1 \
  --launch-template-data "{
    \"InstanceType\": \"t3.medium\"
  }" \
  --region $AWS_REGION

# Update ASG to new version
NEW_VERSION=$(aws ec2 describe-launch-template-versions \
  --launch-template-id lt-0123456789abcdef0 \
  --region $AWS_REGION \
  --query 'LaunchTemplateVersions[0].VersionNumber' \
  --output text)

aws autoscaling update-auto-scaling-group \
  --auto-scaling-group-name prod-peecko-api-asg \
  --launch-template "{LaunchTemplateId=lt-0123456789abcdef0,Version=$NEW_VERSION}" \
  --region $AWS_REGION

# Terminate instances to force upgrade
aws ec2 terminate-instances \
  --instance-ids <OLD_INSTANCE_IDS> \
  --region $AWS_REGION
```

### Database Scaling

```bash
# Check current class
aws rds describe-db-instances \
  --db-instance-identifier prod-peecko-postgres-primary \
  --region $AWS_REGION \
  --query 'DBInstances[0].DBInstanceClass'

# Upgrade to larger instance (causes ~1 min downtime with Multi-AZ)
aws rds modify-db-instance \
  --db-instance-identifier prod-peecko-postgres-primary \
  --db-instance-class db.t3.small \
  --apply-immediately \
  --region $AWS_REGION

# Monitor status
aws rds describe-db-instances \
  --db-instance-identifier prod-peecko-postgres-primary \
  --region $AWS_REGION \
  --query 'DBInstances[0].[DBInstanceStatus,DBInstanceClass,PendingModifiedValues]' \
  --output table
```

---

## Backup & Recovery

### Automated Backup Status
```bash
# Check backup retention
aws rds describe-db-instances \
  --db-instance-identifier prod-peecko-postgres-primary \
  --region $AWS_REGION \
  --query 'DBInstances[0].[BackupRetentionPeriod,LatestRestorableTime]' \
  --output table

# List available backups
aws rds describe-db-snapshots \
  --db-instance-identifier prod-peecko-postgres-primary \
  --region $AWS_REGION \
  --query 'DBSnapshots[*].[DBSnapshotIdentifier,SnapshotCreateTime,Status]' \
  --output table
```

### Point-in-Time Recovery

```bash
# Restore to specific point in time
RESTORE_TIME="2024-04-17T10:30:00Z"  # Use recent time within backup retention

aws rds restore-db-instance-to-point-in-time \
  --source-db-instance-identifier prod-peecko-postgres-primary \
  --target-db-instance-identifier prod-peecko-postgres-pitr-$(date +%s) \
  --restore-time $RESTORE_TIME \
  --multi-az \
  --region $AWS_REGION

# Update application to point to new instance temporarily
# Test data integrity
# If successful, promote to primary:

# 1. Create DNS CNAME or update application config
# 2. Rename old primary (optional)
# 3. Delete old instance after validation
```

### Application Backup to S3
```bash
# Backup application configuration
aws s3 cp /opt/api/config/ s3://prod-peecko-artifacts-<ACCOUNT>/backups/api-config-$(date +%Y%m%d)/ \
  --recursive --region $AWS_REGION

# Schedule automated backups with cron
# 0 2 * * * aws s3 sync /opt/api/config/ s3://prod-peecko-artifacts-<ACCOUNT>/backups/api-config-\$(date +\%Y\%m\%d)/ --region eu-west-1
```

---

## Monitoring & Alerts

### Create Custom Metrics

```bash
# Example: Custom application metric from CloudWatch Logs
aws cloudwatch put-metric-alarm \
  --alarm-name prod-peecko-high-error-rate \
  --alarm-description "Alert when error rate >5%" \
  --metric-name ErrorCount \
  --namespace prod-peecko/application \
  --statistic Sum \
  --period 300 \
  --threshold 50 \
  --comparison-operator GreaterThanThreshold \
  --evaluation-periods 2 \
  --alarm-actions arn:aws:sns:eu-west-1:<ACCOUNT>:prod-peecko-alerts \
  --region $AWS_REGION
```

### View Billing & Cost
```bash
# Current month costs
aws ce get-cost-and-usage \
  --time-period Start=$(date -d "$(date +%Y-%m-01)" +%Y-%m-%d),End=$(date +%Y-%m-%d) \
  --granularity MONTHLY \
  --metrics "UnblendedCost" \
  --group-by Type=DIMENSION,Key=SERVICE \
  --region $AWS_REGION \
  --output table
```

---

## Maintenance Windows

### Recommended Maintenance Schedule

| Time | Task | Frequency | Duration |
|------|------|-----------|----------|
| Sun 04:00 UTC | RDS Maintenance | Weekly | 30 min |
| Sun 02:00 UTC | Database Backup | Daily | Auto |
| Tue 22:00 UTC | App Updates | Monthly | 1 hour |
| Last Fri of Month | Full System Review | Monthly | 2 hours |

### Pre-Maintenance Checklist
```bash
# 1. Notify users (if needed)
# 2. Create backup
aws rds create-db-snapshot \
  --db-instance-identifier prod-peecko-postgres-primary \
  --db-snapshot-identifier prod-peecko-postgres-backup-pre-maintenance-$(date +%Y%m%d) \
  --region $AWS_REGION

# 3. Disable scaling (optional, to prevent scale-ups during maintenance)
aws autoscaling suspend-processes \
  --auto-scaling-group-name prod-peecko-api-asg \
  --region $AWS_REGION

# 4. Monitor during maintenance
# tail -f logs
```

### Post-Maintenance Verification
```bash
# 1. Re-enable scaling
aws autoscaling resume-processes \
  --auto-scaling-group-name prod-peecko-api-asg \
  --region $AWS_REGION

# 2. Run health checks
./daily-healthcheck.sh

# 3. Test API endpoints
ALB_DNS=$(aws elbv2 describe-load-balancers \
  --names prod-peecko-alb \
  --region $AWS_REGION \
  --query 'LoadBalancers[0].DNSName' \
  --output text)

curl -I "http://$ALB_DNS/health"

# 4. Review metrics for anomalies
aws cloudwatch get-dashboard \
  --dashboard-name prod-peecko-api-dashboard \
  --region $AWS_REGION
```

---

## Useful Links

- **AWS Console:** https://eu-west-1.console.aws.amazon.com
- **CloudWatch Dashboard:** https://eu-west-1.console.aws.amazon.com/cloudwatch/home#dashboards:name=prod-peecko-api-dashboard
- **RDS Console:** https://eu-west-1.console.aws.amazon.com/rds/home
- **Auto Scaling Groups:** https://eu-west-1.console.aws.amazon.com/ec2/v2/home#AutoScalingGroups

---

**Document maintained by DevOps team. Last reviewed: April 2026**
