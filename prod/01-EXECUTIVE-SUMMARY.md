# prod-peecko: Executive Summary

## Overview

This document provides a production-ready AWS architecture for a **startup-scale Java API backend** with the following characteristics:

- **User Growth:** 40K → 1M users (Year 1 → Year 5)
- **Peak Load:** 500 concurrent users, 2 daily peaks of 1 hour each
- **Workload:** Read-heavy (80%+ reads), simple queries, infrequent writes
- **Budget:** Startup-optimized (low operational overhead, managed services preferred)
- **Region:** eu-west-1 (Frankfurt)

---

## Architecture Highlights

### Compute
- **2× EC2 instances** (t3.small) in an Auto Scaling Group (2–6 instances)
  - Spans 2 Availability Zones for HA
  - Horizontal scaling for growth
  - Application Load Balancer for traffic distribution

### Database
- **Amazon RDS PostgreSQL** (db.t3.micro)
  - Multi-AZ with automatic failover
  - 35-day automated backup retention
  - Managed by AWS (no operational overhead)
  - Upgradable to db.t3.small in Year 2

### Network
- **VPC** with public/private subnets in 2 AZs
- **NAT Gateways** for secure outbound Internet access from private subnets
- **Security Groups** enforcing least privilege
- **Application Load Balancer** with HTTPS/TLS termination

### Caching (Phase 2)
- **ElastiCache Redis** (optional, added only if RDS becomes bottleneck)
  - Typical trigger: db.t3.micro CPU >60% or query latency >50ms
  - Cost: +$20–30/month

### CDN (Phase 2)
- **CloudFront** for static assets if frontend is bundled
  - Reduces bandwidth costs and improves global performance

---

## Why These Choices?

### EC2 over ECS/Lambda
| Factor | EC2 | ECS Fargate | Lambda |
|--------|-----|-----------|--------|
| **Cost (24/7)** | ✅ Lowest (~$30/mo) | ❌ $40–80/mo | ❌ $200+/mo |
| **Cold Start** | ✅ None | ✅ <5s | ❌ 2–10s (Java) |
| **Java Ecosystem** | ✅ Simple | ⚠️ Complex images | ❌ Painful |
| **Operational Ease** | ✅ Simple | ⚠️ Medium | ✅ Easiest |

**Decision:** EC2 is the sweet spot for startup Java APIs with 24/7 uptime.

### RDS over Self-Managed
- Automated backups & point-in-time recovery
- Zero-downtime multi-AZ failover
- Minimal operational overhead
- Cost difference (+$50–100/mo) is worth the peace of mind

### ALB over NLB/Classic
- Layer 7 (application-aware) routing
- HTTPS/TLS termination
- Health checks integrated with Auto Scaling
- Cost: ~$16/month (lowest-cost option for this workload)

### No Caching (Phase 1)
- PostgreSQL handles ~1,000 QPS easily
- 500 peak concurrent ≈ 100–200 QPS
- Network latency dominates, not database latency
- Caching added only when RDS CPU/latency becomes bottleneck

---

## Cost Breakdown

### Year 1: Lean Startup Phase

| Component | Config | Monthly | Annual |
|-----------|--------|---------|--------|
| **EC2** | 2× t3.small | $28.80 | $345.60 |
| **RDS PostgreSQL** | db.t3.micro, Multi-AZ | $60.00 | $720.00 |
| **ALB** | Baseline | $16.00 | $192.00 |
| **NAT Gateways** | 2× (1 per AZ) | $32.00 | $384.00 |
| **EBS Storage** | 100 GB gp3 | $10.00 | $120.00 |
| **Data Transfer** | Outbound to Internet | $15.00 | $180.00 |
| **CloudWatch Logs** | 5 GB/day | $3.00 | $36.00 |
| **Route 53** | Hosted zone | $0.50 | $6.00 |
| **S3** | Logs/Backups | $2.50 | $30.00 |
| **ACM Certificate** | HTTPS (free) | $0.00 | $0.00 |
| **Total** | | **$167.80** | **$1,913.60** |

### Year 2–3: Growth Phase (Estimated)

**Assumptions:** Scaling to higher load, potential caching, CDN  
**Estimated Cost:** $400–600/month ($4,800–7,200/year)

### Cost Optimizations Available

1. **Reserved Instances:** Save 30–40% on EC2/RDS
   - 1-year commitment: ~$18/month EC2, ~$45/month RDS
   - **Annual savings:** ~$270

2. **Spot Instances:** 70% discount for non-critical workloads
   - Suitable for scaling up beyond base capacity

3. **CloudFront for Static Assets:** Save egress costs
   - Typical savings: $5–10/month per GB of assets

---

## Implementation Timeline

| Phase | Tasks | Duration | Cumulative |
|-------|-------|----------|-----------|
| **1** | VPC, Networking, NAT, Routing | 15 min | 15 min |
| **2** | Security Groups | 5 min | 20 min |
| **3** | RDS PostgreSQL | 20 min | 40 min |
| **4** | EC2, IAM, Launch Template, ASG | 20 min | 60 min |
| **5** | ALB, Target Groups, Health Checks | 10 min | 70 min |
| **6** | Route 53, ACM, HTTPS | 30 min | 100 min |
| **7** | Application Deployment | 15 min | 115 min |
| **8** | Monitoring, Alarms, Dashboards | 10 min | 125 min |
| | **Total (first deployment)** | | **~2 hours** |

Subsequent deployments (zero-downtime): **5–10 minutes**

---

## Key Features

### High Availability
- ✅ Multi-AZ deployment (2 AZs)
- ✅ Auto Scaling (2–6 instances)
- ✅ Automated RDS failover
- ✅ Load Balancer for traffic distribution
- ✅ Health checks with auto-replacement

### Security
- ✅ Private subnets for API servers (no public IPs)
- ✅ Private database subnet (no public access)
- ✅ Security groups with least privilege
- ✅ Encryption at rest (EBS, RDS)
- ✅ HTTPS/TLS for all traffic
- ✅ Secrets Manager for credentials
- ✅ CloudTrail for audit logging

### Scalability
- ✅ Horizontal: Auto Scaling for compute (+6 instances max)
- ✅ Vertical: Upgrade instance types (t3.small → t3.medium → t3.large)
- ✅ Database: RDS scaling (db.t3.micro → db.t3.small → db.t3.medium)
- ✅ Caching: Add ElastiCache if needed (Phase 2)
- ✅ CDN: CloudFront for static assets (Phase 2)

### Operational Excellence
- ✅ CloudWatch monitoring (metrics, logs, alarms)
- ✅ Automated backups & disaster recovery
- ✅ Zero-downtime deployments via rolling updates
- ✅ Systems Manager Session Manager for secure shell access (no SSH keys needed)
- ✅ Managed services reduce operational burden

### Cost Efficiency
- ✅ Minimal baseline cost ($168/month for small workload)
- ✅ Pay-as-you-grow (add instances/capacity as needed)
- ✅ Reserved Instances for cost savings (Year 2+)
- ✅ Avoid over-provisioning with right-sizing

---

## Resource Naming Convention

All resources use the `prod-peecko` prefix:

```
prod-peecko-vpc
prod-peecko-public-subnet-a
prod-peecko-public-subnet-b
prod-peecko-private-subnet-a
prod-peecko-private-subnet-b
prod-peecko-db-subnet-a
prod-peecko-db-subnet-b
prod-peecko-alb-sg
prod-peecko-api-sg
prod-peecko-db-sg
prod-peecko-postgres-primary
prod-peecko-api-asg
prod-peecko-alb
prod-peecko-api-tg
prod-peecko-api-template
prod-peecko-ec2-role
prod-peecko-ec2-profile
prod-peecko-api-key
```

---

## Deployment Readiness Checklist

### Pre-Deployment (Week 1)
- [ ] AWS account created and configured
- [ ] Team members given IAM access
- [ ] AWS CLI installed locally
- [ ] Java application builds cleanly to JAR
- [ ] Database schema/migrations prepared
- [ ] Load testing environment ready (locust, JMeter)

### Infrastructure Setup (Day 1–2)
- [ ] VPC and networking deployed
- [ ] RDS database created and tested
- [ ] EC2 instances and ASG configured
- [ ] ALB and health checks working
- [ ] HTTPS certificate installed
- [ ] DNS records pointing to ALB

### Application Deployment (Day 2–3)
- [ ] Application JAR built and uploaded to S3
- [ ] Environment variables configured (DB connection, secrets)
- [ ] Health endpoint (/health) responding
- [ ] Basic smoke tests passing
- [ ] Monitoring and alerts configured

### Go-Live (Day 3)
- [ ] Traffic gradually routed to new infrastructure
- [ ] 24/7 on-call engineer assigned
- [ ] Incident response procedures documented
- [ ] Runbooks tested
- [ ] User communication sent

---

## Scaling Triggers & Actions

### Horizontal Scaling (Add Instances)

**When to trigger:**
- EC2 CPU >75% for >5 minutes
- ALB target response time >500ms
- Active connections approaching connection pool limit

**Action:** ASG automatically scales out (you can manually increase desired capacity)

### Vertical Scaling (Bigger Instances)

**When to trigger:**
- Single instance CPU maxing out (>80%)
- Memory pressure (>80%)
- Not resolved by horizontal scaling

**Action:** Update launch template, terminate old instances (rolling replacement)

### Database Scaling

**When to trigger:**
- RDS CPU >60%
- Database queries >100ms (p99)
- Connection pool >80% utilized

**Action:** Upgrade to db.t3.small (minimal downtime with Multi-AZ)

### Caching Addition (Phase 2)

**When to trigger:**
- RDS becomes bottleneck (from metrics above)
- Same queries repeated 80%+ of the time
- Read latency unacceptable despite vertical scaling

**Action:** Add ElastiCache Redis cluster (+$20–30/month)

---

## Monitoring & Alerts

### Key Metrics to Monitor

| Metric | Threshold | Action |
|--------|-----------|--------|
| **EC2 CPU** | >75% | Check app load, consider scaling |
| **RDS CPU** | >60% | Monitor queries, consider caching |
| **RDS Connections** | >80 (of 100) | Increase connection pool, upgrade DB |
| **ALB Response Time** | >500ms | Check EC2/RDS, enable caching |
| **Target Health** | <100% healthy | Investigate instance/app issues |
| **Error Rate** | >1% of requests | Check logs, investigate root cause |
| **Disk I/O** | Sustained >80% | Upgrade EBS throughput or query optimization |

### Alert Channels
- **Email:** Via SNS topic (prod-peecko-alerts)
- **Optional:** Slack, PagerDuty (configure via SNS → Webhook)

---

## Disaster Recovery

### RTO (Recovery Time Objective)
- **EC2 failure:** <5 minutes (ASG auto-replace)
- **Single instance failure:** <1 minute (ALB reroute)
- **RDS failure:** <2 minutes (Multi-AZ auto-failover)
- **Region failure:** ~1 hour (manual recovery to different region)

### RPO (Recovery Point Objective)
- **Database:** 5 minutes (backup frequency)
- **Application:** 0 minutes (stateless)
- **Configuration:** Automated via Infrastructure-as-Code

### Backup Strategy
- **Daily automated RDS snapshots** (35-day retention)
- **Manual snapshots** before major changes
- **Application code** in version control (GitHub/GitLab)
- **Configuration** versioned in Secrets Manager

### Recovery Steps
1. **RDS recovery:** Restore from snapshot (creates new instance in ~5 minutes)
2. **EC2 recovery:** Auto Scaling group automatically replaces failed instances
3. **Full region failure:** Restore RDS snapshot to different region, update DNS

---

## Security Checklist

- [ ] VPC security groups enforce least privilege
- [ ] Database is NOT publicly accessible
- [ ] RDS password stored in Secrets Manager (not in code/config)
- [ ] EC2 instances have IAM role (no credentials in code)
- [ ] All traffic encrypted in transit (HTTPS)
- [ ] All data encrypted at rest (EBS, RDS, S3)
- [ ] CloudTrail enabled for audit logging
- [ ] VPC Flow Logs enabled for network monitoring
- [ ] ACM certificate auto-renewal enabled
- [ ] Security groups reviewed monthly
- [ ] Database backups encrypted
- [ ] Secrets rotated every 90 days

---

## Next Steps (After Deployment)

### Immediate (Week 1–2)
1. Run load tests (JMeter, Locust) to validate capacity
2. Set up billing alerts for unexpected costs
3. Train team on monitoring and incident response
4. Document any custom application metrics

### Short-term (Month 1–3)
1. Collect baseline metrics (response time, throughput, errors)
2. Optimize slow queries based on monitoring data
3. Consider Reserved Instances for cost savings
4. Plan capacity for next 12 months

### Medium-term (Month 3–6)
1. Evaluate caching needs (ElastiCache)
2. Set up multi-region disaster recovery
3. Implement automated schema migrations
4. Add CloudFront for static assets (if applicable)

### Long-term (Year 2+)
1. Plan for 1M user scale (database read replicas, sharding)
2. Consider managed services for new features (Lambda for async tasks, SQS for queues)
3. Evaluate Kubernetes (EKS) if microservices architecture needed
4. Implement sophisticated traffic analysis and DDoS protection

---

## Support & Documentation

### Key Documents
1. **aws-architecture-guide.md** — Complete technical setup guide with CLI commands
2. **operational-runbook.md** — Daily operations, troubleshooting, incident response
3. **setup-infrastructure.sh** — Automated setup script (automates Phases 1–3)

### Getting Help
- **AWS Support:** https://console.aws.amazon.com/support
- **CloudWatch Logs:** https://eu-west-1.console.aws.amazon.com/logs
- **RDS Console:** https://eu-west-1.console.aws.amazon.com/rds
- **EC2 Console:** https://eu-west-1.console.aws.amazon.com/ec2

### Common Issues
- **Instance not healthy:** Check security groups and application logs
- **Slow API:** Check RDS CPU and database query performance
- **Database connection errors:** Verify security groups and credentials
- **Deployment failures:** Check launch template configuration and AMI

---

## Estimated Monthly Cost Progression

| Year | Users | Instances | RDS | Total/Month |
|------|-------|-----------|-----|-------------|
| **Year 1** | 40K | 2× t3.small | db.t3.micro | $168 |
| **Year 2** | 200K | 3× t3.medium | db.t3.small | $320 |
| **Year 3** | 500K | 4× t3.medium | db.t3.medium | $480 |
| **Year 4** | 750K | 6× t3.large | db.t3.large | $720 |
| **Year 5** | 1M | 8× t3.large + cache | db.t3.xlarge | $1,200 |

*Estimates include Reserved Instances (30–40% discount), CloudFront, and ElastiCache (Year 3+)*

---

## Conclusion

This architecture is designed to:

1. **Start lean** ($168/month in Year 1)
2. **Scale efficiently** (pay-as-you-grow)
3. **Minimize operations** (managed services)
4. **Maintain reliability** (99.9% uptime SLA possible)
5. **Support growth** (from 40K to 1M users)

The infrastructure is **production-grade** from day one, with built-in high availability, security, and monitoring. As your business grows, scaling is straightforward—add instances, upgrade database tier, or introduce caching.

**Ready to deploy?** Start with the main architecture guide and follow the step-by-step instructions.

---

**Document Version:** 1.0  
**Last Updated:** April 2026  
**Author:** DevOps Architecture Team
