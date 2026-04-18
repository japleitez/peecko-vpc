# prod-peecko: Quick Reference Card

## Environment Variables (Save to ~/.bashrc or ~/.zshrc)

```bash
export AWS_REGION=eu-west-1
export AWS_PROFILE=default
export RESOURCE_PREFIX=prod-peecko
export STATE_FILE=/tmp/prod-peecko-state.json
```

---

## Critical Commands (Bookmark These!)

### Health Check (5 seconds)
```bash
# Run every morning
aws ec2 describe-instances --filters "Name=tag:aws:autoscaling:groupName,Values=prod-peecko-api-asg" --region $AWS_REGION --query 'Reservations[*].Instances[*].[InstanceId,InstanceState.Name]' --output table

aws rds describe-db-instances --db-instance-identifier prod-peecko-postgres-primary --region $AWS_REGION --query 'DBInstances[0].DBInstanceStatus' --output text

aws elbv2 describe-target-health --target-group-arn "arn:aws:elasticloadbalancing:eu-west-1:$(aws sts get-caller-identity --query Account --output text):targetgroup/prod-peecko-api-tg/*" --region $AWS_REGION --output table
```

### Get API Endpoint
```bash
aws elbv2 describe-load-balancers --names prod-peecko-alb --region $AWS_REGION --query 'LoadBalancers[0].DNSName' --output text
```

### Connect to Instance
```bash
INSTANCE_ID=$(aws ec2 describe-instances --filters "Name=tag:aws:autoscaling:groupName,Values=prod-peecko-api-asg" --region $AWS_REGION --query 'Reservations[0].Instances[0].InstanceId' --output text)
aws ssm start-session --target $INSTANCE_ID --region $AWS_REGION
```

### View Logs
```bash
aws logs tail /aws/ec2/prod-peecko-api --follow --region $AWS_REGION
```

### Check Metrics
```bash
aws cloudwatch get-metric-statistics \
  --namespace AWS/EC2 \
  --metric-name CPUUtilization \
  --dimensions Name=AutoScalingGroupName,Value=prod-peecko-api-asg \
  --start-time "$(date -u -d '1 hour ago' +%Y-%m-%dT%H:%M:%S)" \
  --end-time "$(date -u +%Y-%m-%dT%H:%M:%S)" \
  --period 300 \
  --statistics Average,Maximum \
  --region $AWS_REGION
```

---

## Resource IDs (Fill In After Deployment)

| Resource | ID | Console Link |
|----------|----|----|
| **VPC** | prod-peecko-vpc | https://console.aws.amazon.com/vpc |
| **RDS** | prod-peecko-postgres-primary | https://console.aws.amazon.com/rds |
| **ALB** | prod-peecko-alb | https://console.aws.amazon.com/ec2 (Load Balancers) |
| **ASG** | prod-peecko-api-asg | https://console.aws.amazon.com/ec2 (Auto Scaling Groups) |
| **Security Group (API)** | prod-peecko-api-sg | https://console.aws.amazon.com/ec2 (Security Groups) |
| **Security Group (DB)** | prod-peecko-db-sg | https://console.aws.amazon.com/ec2 (Security Groups) |
| **Launch Template** | prod-peecko-api-template | https://console.aws.amazon.com/ec2 (Launch Templates) |
| **IAM Role** | prod-peecko-ec2-role | https://console.aws.amazon.com/iam |
| **CloudWatch Dashboard** | prod-peecko-api-dashboard | https://console.aws.amazon.com/cloudwatch |
| **SNS Topic (Alerts)** | prod-peecko-alerts | https://console.aws.amazon.com/sns |
| **Secrets Manager** | prod-peecko/postgres/master-password | https://console.aws.amazon.com/secretsmanager |
| **S3 Bucket (Artifacts)** | prod-peecko-artifacts-<ACCOUNT_ID> | https://console.aws.amazon.com/s3 |

---

## Incident Response Flow

### Step 1: Assess (30 seconds)
```bash
# Get ASG status
aws autoscaling describe-auto-scaling-groups --auto-scaling-group-names prod-peecko-api-asg --region $AWS_REGION

# Get target health
TARGET_GROUP_ARN=$(aws elbv2 describe-target-groups --names prod-peecko-api-tg --region $AWS_REGION --query 'TargetGroups[0].TargetGroupArn' --output text)
aws elbv2 describe-target-health --target-group-arn $TARGET_GROUP_ARN --region $AWS_REGION --output table

# Check logs for errors
aws logs tail /aws/ec2/prod-peecko-api --lines 100 --region $AWS_REGION
```

### Step 2: Diagnose (2 minutes)
```bash
# Connect to instance
INSTANCE_ID=$(aws ec2 describe-instances --filters "Name=tag:aws:autoscaling:groupName,Values=prod-peecko-api-asg" --region $AWS_REGION --query 'Reservations[0].Instances[0].InstanceId' --output text)
aws ssm start-session --target $INSTANCE_ID --region $AWS_REGION

# Inside instance:
# systemctl status peecko-api
# journalctl -u peecko-api -n 50
# curl http://localhost:8080/health
# free -h
# top -n 1
```

### Step 3: Remediate (varies)
- **App crashed:** `sudo systemctl restart peecko-api`
- **Out of memory:** Increase instance type or add instance
- **Database down:** RDS Multi-AZ should auto-failover
- **Deployment issue:** Rollback to previous version

---

## Scaling Decision Tree

```
Is API CPU >75% for >5 min?
├─ YES: Scale out (add instance)
│   aws autoscaling update-auto-scaling-group \
│     --auto-scaling-group-name prod-peecko-api-asg \
│     --desired-capacity 3 --region $AWS_REGION
│
└─ NO: Monitor further

Is single instance maxed out?
├─ YES: Upgrade instance type
│   aws ec2 create-launch-template-version \
│     --launch-template-name prod-peecko-api-template \
│     --launch-template-data '{"InstanceType":"t3.medium"}'
│
└─ NO: Check database

Is RDS CPU >60% or response time >100ms?
├─ YES: Add caching or upgrade RDS
│   aws rds modify-db-instance \
│     --db-instance-identifier prod-peecko-postgres-primary \
│     --db-instance-class db.t3.small \
│     --apply-immediately --region $AWS_REGION
│
└─ NO: System is healthy
```

---

## Common Issues & Fixes

### "Unhealthy targets"
```bash
# 1. Check security group
aws ec2 describe-security-groups --group-ids $(aws ec2 describe-instances --instance-ids <ID> --region $AWS_REGION --query 'Reservations[0].Instances[0].SecurityGroups[0].GroupId' --output text) --region $AWS_REGION

# 2. Check app is running
aws ssm start-session --target <INSTANCE_ID>
sudo systemctl status peecko-api
curl http://localhost:8080/health

# 3. Check logs
sudo tail -f /var/log/peecko-api.log
```

### "Database connection refused"
```bash
# 1. Get RDS endpoint
RDS_ENDPOINT=$(aws rds describe-db-instances --db-instance-identifier prod-peecko-postgres-primary --region $AWS_REGION --query 'DBInstances[0].Endpoint.Address' --output text)

# 2. Test from instance
aws ssm start-session --target <INSTANCE_ID>
psql -h $RDS_ENDPOINT -U postgres -d peecko_db -c "SELECT 1"

# 3. Check security group allows port 5432 from API SG
aws ec2 describe-security-groups --group-ids prod-peecko-db-sg --region $AWS_REGION --query 'SecurityGroups[0].IpPermissions' --output table
```

### "High CPU (>90%)"
```bash
# 1. Check which process
aws ssm start-session --target <INSTANCE_ID>
top -n 1
ps aux --sort=-%cpu | head -5

# 2. Check Java app
jps -l
jcmd <PID> Thread.print | grep -c "tid"

# 3. Scale up
aws autoscaling update-auto-scaling-group --auto-scaling-group-name prod-peecko-api-asg --desired-capacity 4 --region $AWS_REGION
```

### "Disk full"
```bash
# Check disk usage
aws ssm start-session --target <INSTANCE_ID>
df -h
du -sh /opt/api /var/log

# Increase EBS volume (requires terminating and relaunching)
```

---

## Cost Monitoring

### Daily Cost Check
```bash
aws ce get-cost-and-usage \
  --time-period Start=$(date -d "$(date +%Y-%m-01)" +%Y-%m-%d),End=$(date +%Y-%m-%d) \
  --granularity DAILY \
  --metrics "UnblendedCost" \
  --filter file://cost-filter.json \
  --group-by Type=DIMENSION,Key=SERVICE \
  --region $AWS_REGION
```

### Budget Alert
```bash
aws budgets create-budget \
  --account-id $(aws sts get-caller-identity --query Account --output text) \
  --budget file://budget.json \
  --notifications-with-subscribers file://notifications.json \
  --region $AWS_REGION
```

---

## Deployment Checklist

- [ ] Code reviewed and tested locally
- [ ] JAR built: `mvn clean package -DskipTests`
- [ ] Uploaded to S3: `aws s3 cp target/api.jar s3://prod-peecko-artifacts-<ACCOUNT>/api.jar`
- [ ] Health endpoint responds: `/health` → HTTP 200
- [ ] Database migrations applied (if needed)
- [ ] Environment variables configured in user-data
- [ ] Launch template updated
- [ ] Auto Scaling Group set to desired capacity ≥2
- [ ] Check target health: All "healthy"
- [ ] Test API endpoint via ALB DNS
- [ ] Monitor logs for errors: `aws logs tail /aws/ec2/prod-peecko-api --follow`

---

## Critical Thresholds

| Metric | Warning | Critical | Action |
|--------|---------|----------|--------|
| EC2 CPU | >60% | >80% | Check app, scale out |
| RDS CPU | >50% | >75% | Upgrade or add cache |
| DB Connections | >70% | >90% | Increase pool, upgrade |
| ALB Response Time | >300ms | >1s | Debug app/DB |
| Error Rate | >0.5% | >2% | Check logs |
| Disk Usage | >80% | >95% | Expand volume |
| Network In/Out | >10 Mbps | >50 Mbps | Check query volume |

---

## Useful Links

| Resource | URL |
|----------|-----|
| **AWS Console (Home)** | https://eu-west-1.console.aws.amazon.com |
| **EC2 Dashboard** | https://eu-west-1.console.aws.amazon.com/ec2 |
| **RDS Dashboard** | https://eu-west-1.console.aws.amazon.com/rds |
| **CloudWatch Logs** | https://eu-west-1.console.aws.amazon.com/logs |
| **CloudWatch Dashboard** | https://eu-west-1.console.aws.amazon.com/cloudwatch/home#dashboards: |
| **Billing Dashboard** | https://console.aws.amazon.com/billing |
| **IAM Console** | https://console.aws.amazon.com/iam |
| **VPC Console** | https://eu-west-1.console.aws.amazon.com/vpc |
| **Secrets Manager** | https://eu-west-1.console.aws.amazon.com/secretsmanager |

---

## On-Call Procedure

### Before Going On-Call
- [ ] Familiarize with this quick reference
- [ ] Test incident response flow
- [ ] Have phone access to AWS console
- [ ] Save critical URLs as bookmarks
- [ ] Brief with outgoing on-call engineer

### While On-Call
- **Goal:** Stabilize within 5 minutes, restore within 15 minutes
- **Escalate if:** You can't diagnose in 10 minutes
- **Communicate:** Update Slack/status page every 5 minutes
- **Document:** Log all actions in incident tracking system

### After Incident
- [ ] Review what happened
- [ ] Update runbook if procedure was unclear
- [ ] Consider alerting threshold changes
- [ ] Share learnings with team

---

## Cheat Sheet: One-Liners

```bash
# Restart all instances (forces rolling replacement)
aws ec2 terminate-instances --instance-ids $(aws ec2 describe-instances --filters "Name=tag:aws:autoscaling:groupName,Values=prod-peecko-api-asg" --query 'Reservations[*].Instances[*].InstanceId' --output text) --region eu-west-1

# Get ALB DNS
aws elbv2 describe-load-balancers --names prod-peecko-alb --region eu-west-1 --query 'LoadBalancers[0].DNSName' --output text | xargs -I {} curl -I http://{}

# Count healthy targets
TARGET_GROUP=$(aws elbv2 describe-target-groups --names prod-peecko-api-tg --region eu-west-1 --query 'TargetGroups[0].TargetGroupArn' --output text)
aws elbv2 describe-target-health --target-group-arn $TARGET_GROUP --region eu-west-1 --query 'length(TargetHealthDescriptions[?TargetHealth.State==`healthy`])'

# Get database password
aws secretsmanager get-secret-value --secret-id prod-peecko/postgres/master-password --region eu-west-1 --query 'SecretString' | jq -r '.password'

# Check RDS status
aws rds describe-db-instances --db-instance-identifier prod-peecko-postgres-primary --region eu-west-1 --query 'DBInstances[0].[DBInstanceStatus,DBInstanceClass,StorageType,AllocatedStorage]'

# Tail logs with grep
aws logs tail /aws/ec2/prod-peecko-api --follow --region eu-west-1 | grep -i error

# Monitor scaling events
watch -n 5 'aws autoscaling describe-scaling-activities --auto-scaling-group-name prod-peecko-api-asg --region eu-west-1 --max-records 5 --query "Activities[*].[StartTime,Description,StatusCode]" --output table'
```

---

## Emergency Contacts

| Role | Name | Phone | Slack |
|------|------|-------|-------|
| DevOps Lead | | | |
| Principal Engineer | | | |
| AWS Account Owner | | | |
| Database Admin | | | |
| On-Call Escalation | | | |

---

**Last Updated:** April 2026  
**Print this and keep near your desk during on-call rotation!**
