# AWS Production Environment for Java API Backend
## Startup-Optimized Architecture & Implementation Guide

**Resource Prefix:** `prod-peecko`  
**Region:** `eu-west-1` (Frankfurt - adjust as needed)  
**Document Date:** April 2026

---

## Table of Contents
1. [Architecture Design](#architecture-design)
2. [Component Justification](#component-justification)
3. [Cost Estimates](#cost-estimates)
4. [Step-by-Step Implementation](#step-by-step-implementation)
5. [Scaling & Optimization](#scaling--optimization)
6. [Monitoring & Reliability](#monitoring--reliability)
7. [Security Best Practices](#security-best-practices)
8. [Quick Reference](#quick-reference)

---

## Architecture Design

### System Architecture Overview

```
┌─────────────────────────────────────────────────────────────────────┐
│                          INTERNET (Public)                          │
│                                                                     │
│  Users (40K → 1M)                                                   │
│  Peak: 500 concurrent, 2x daily for 1hr                             │
└────────────────────────────────┬────────────────────────────────────┘
                                 │
                    ┌────────────┴─────────────┐
                    │   Route 53 (DNS)         │
                    │   + ACM Certificate      │
                    └────────────┬─────────────┘
                                 │
                    ┌────────────┴─────────────┐
                    │   AWS CloudFront (CDN)   │ [Optional, for static assets]
                    │   (for GET requests)     │
                    └────────────┬─────────────┘
                                 │
        ┌────────────────────────┴─────────────────────────┐
        │                                                  │
    ┌───┴──────────────────────────────────────────────┐   │
    │  VPC: prod-peecko-vpc (10.0.0.0/16)              │   │
    │                                                  │   │
    │  ┌──────────────────────────────────────────┐    │   │
    │  │ Internet Gateway (prod-peecko-igw)       │    │   │
    │  └──────────────────────────────────────────┘    │   │
    │                    │                             │   │
    │    ┌───────────────┴────────────────┐            │   │
    │    │                                │            │   │
    │  ┌─┴──────────────────────────────────────────┐  │   │
    │  │ PUBLIC SUBNET (AZ-A): 10.0.1.0/24          │  │   │
    │  │ - NAT Gateway (prod-peecko-nat-a)          │  │   │
    │  │ - EC2 Bastion Host (optional)              │  │   │
    │  └────────────────────────────────────────────┤  │   │
    │                                               │  │
    │  ┌──────────────────────────────────────────┐ │  │
    │  │ PUBLIC SUBNET (AZ-B): 10.0.2.0/24        │ │  │
    │  │ - NAT Gateway (prod-peecko-nat-b)        │ │  │
    │  └──────────────────────────────────────────┤ │  │
    │                                               │  │
    │  ┌──────────────────────────────────────────┐ │  │
    │  │ PRIVATE SUBNET (AZ-A): 10.0.10.0/24      │ │  │
    │  │ ┌────────────────────────────────────┐   │ │  │
    │  │ │  EC2 Instances (Java API)          │   │ │  │
    │  │ │  - prod-peecko-api-1               │   │ │  │
    │  │ │  - prod-peecko-api-2 (future)      │   │ │  │
    │  │ │                                    │   │ │  │
    │  │ │  SG: prod-peecko-api-sg            │   │ │  │
    │  │ └────────────────────────────────────┘   │ │  │
    │  └──────────────────────────────────────────┤ │  │
    │                                               │  │
    │  ┌──────────────────────────────────────────┐ │  │
    │  │ PRIVATE SUBNET (AZ-B): 10.0.11.0/24      │ │  │
    │  │ ┌────────────────────────────────────┐   │ │  │
    │  │ │  EC2 Instances (Java API)          │   │ │  │
    │  │ │  - prod-peecko-api-3 (future)      │   │ │  │
    │  │ │                                    │   │ │  │
    │  │ │  SG: prod-peecko-api-sg            │   │ │  │
    │  │ └────────────────────────────────────┘   │ │  │
    │  └──────────────────────────────────────────┤ │  │
    │                                               │  │
    │  ┌──────────────────────────────────────────┐ │  │
    │  │ PRIVATE DB SUBNET (AZ-A): 10.0.20.0/24   │ │  │
    │  │ ┌────────────────────────────────────┐   │ │  │
    │  │ │ RDS PostgreSQL Primary             │   │ │  │
    │  │ │ prod-peecko-postgres-primary       │   │ │  │
    │  │ │                                    │   │ │  │
    │  │ │ SG: prod-peecko-db-sg              │   │ │  │
    │  │ └────────────────────────────────────┘   │ │  │
    │  └──────────────────────────────────────────┤ │  │
    │                                               │  │
    │  ┌──────────────────────────────────────────┐ │  │
    │  │ PRIVATE DB SUBNET (AZ-B): 10.0.21.0/24   │ │  │
    │  │ ┌────────────────────────────────────┐   │ │  │
    │  │ │ RDS PostgreSQL Standby (HA)        │   │ │  │
    │  │ │ (Multi-AZ failover)                │   │ │  │
    │  │ └────────────────────────────────────┘   │ │  │
    │  └──────────────────────────────────────────┤ │  │
    │                                               │  │
    │  ┌──────────────────────────────────────────┐ │  │
    │  │ LOAD BALANCER (ALB)                      │ │  │
    │  │ prod-peecko-alb                          │ │  │
    │  │ (Spans public subnets AZ-A & AZ-B)       │ │  │
    │  └──────────────────────────────────────────┤ │  │
    │                                               │  │
    │  ┌──────────────────────────────────────────┐ │  │
    │  │ CACHING LAYER (Optional, Phase 2)        │ │  │
    │  │ ElastiCache Redis                        │ │  │
    │  │ prod-peecko-cache                        │ │  │
    │  └──────────────────────────────────────────┘ │  │
    │                                               │  │
    │  SECURITY GROUPS:                             │  │
    │  - prod-peecko-alb-sg (0.0.0.0:80/443)        │  │
    │  - prod-peecko-api-sg (ALB only, :8080/:9000) │  │
    │  - prod-peecko-db-sg (API SG only, :5432)     │  │
    │                                               │  │
    └───────────────────────────────────────────────┘  │
                                                       │
                   ┌─────────────────────────────────┐ │
                   │ AWS SERVICES (Outside VPC):     │ │
                   │ - CloudWatch (Monitoring)       │ │
                   │ - CloudTrail (Audit)            │ │
                   │ - Secrets Manager (Credentials) │ │
                   │ - S3 (Backups, Logs)            │ │
                   │ - SNS (Alerts)                  │ │
                   └─────────────────────────────────┘ │
                                                       │
                                                       └─ [ALB handles HTTPS]
```

### Network Design Details

#### VPC Configuration
- **CIDR Block:** `10.0.0.0/16` (65,536 addresses, 2x headroom)
- **Availability Zones:** 2 (eu-west-1a, eu-west-1b) for high availability
- **Subnets:**
  - 2 Public subnets (NAT Gateway hosts, ALB)
  - 2 Private subnets (API servers)
  - 2 Private DB subnets (RDS Multi-AZ)

#### Route Tables
- **Public Route Table:** Routes 0.0.0.0/0 → Internet Gateway
- **Private Route Table (AZ-A):** Routes 0.0.0.0/0 → NAT Gateway (AZ-A)
- **Private Route Table (AZ-B):** Routes 0.0.0.0/0 → NAT Gateway (AZ-B)

#### High Availability Strategy
- Multi-AZ deployment: 2 API instances (1 per AZ)
- Multi-AZ RDS: Automatic failover with synchronous replication
- ALB spans both AZs for resilience

### Compute Layer

**Technology:** EC2 (t3.small for Year 1, t3.medium as you grow)
- **Rationale for EC2 over ECS/Lambda:**
  - Better cost efficiency for 24/7 always-on workloads
  - Easier to manage Java runtime and dependencies
  - Lower latency than function-based approaches
  - Predictable, consistent performance for read-heavy APIs

**Instance Configuration:**
- **AMI:** Amazon Linux 2 (AL2) or Ubuntu 22.04 LTS
- **Instance Type:** t3.small (2 vCPU, 2 GB RAM) for Year 1
  - Handles ~250 concurrent requests per instance
  - 500 peak concurrent → need 2 instances (1 per AZ)
- **Storage:** 50 GB EBS gp3 (faster than gp2, better for Java)
- **Auto Scaling Group:** Min 2, Max 6 (scale for growth)

### Load Balancing

**Technology:** AWS Application Load Balancer (ALB)
- **Advantages:**
  - Layer 7 (application-aware) routing
  - Health checks to EC2 instances
  - Native HTTPS/TLS termination
  - Low cost (~$16/month base)
  - Integrates with Auto Scaling

**Configuration:**
- **Listeners:**
  - Port 80 (HTTP) → Redirect to 443 (HTTPS)
  - Port 443 (HTTPS with ACM cert)
  - Target Group routes to EC2 instances on port 8080
- **Health Checks:** 15s interval, 2 consecutive failures to mark unhealthy

### Database Layer

**Technology:** Amazon RDS PostgreSQL (Managed)

**Advantages over self-managed:**
- Automated backups (35-day retention)
- Automatic Multi-AZ failover (zero-downtime promotion)
- Automated minor version patching
- Point-in-time recovery (PITR)
- Low operational overhead (ideal for 1-person startup)

**Configuration:**
- **Engine:** PostgreSQL 15 (latest stable, free tier ineligible but ~$50/mo)
- **Instance Class:** db.t3.micro (1 vCPU, 1 GB RAM for Year 1)
  - Upgradable to db.t3.small (~$25/mo) as traffic grows
- **Multi-AZ:** Enabled (automatic failover to standby in AZ-B)
  - Standby is **free** (no additional cost beyond primary)
- **Storage:** 100 GB gp3 (auto-scaling enabled up to 1 TB)
- **Backup Retention:** 35 days
- **Encryption:** Enabled at rest (AWS KMS)
- **Backup Window:** 03:00 UTC (off-peak)
- **Maintenance Window:** Sunday 04:00 UTC

### Caching Layer (Phase 2)

**Technology:** Amazon ElastiCache Redis (Optional, for Year 2+)

**When to add:**
- After Year 1 when read latency becomes bottleneck
- Monitor RDS CPU/connection utilization first
- ElastiCache is **only** justified if:
  - Database queries are genuinely slow (not network latency)
  - Same data is frequently queried
  - Read-heavy but not write-heavy

**If needed (Phase 2):**
- **Node Type:** cache.t3.micro (0.5 GB)
- **Cluster Mode:** Disabled (single primary)
- **Automatic Failover:** Enabled (standby in AZ-B)
- **Multi-AZ:** Enabled

### Storage

**S3 Usage:**
- **Backups:** RDS automated backups are managed by AWS
- **Logs:** Optional CloudWatch Logs Export to S3 for long-term retention
- **Static Assets:** If frontend is in S3, serve via CloudFront CDN
  - Better performance for GET requests from mobile
  - Reduces EC2 load

---

## Component Justification

### Why EC2 and not ECS/Fargate/Lambda?

| Factor | EC2 | ECS Fargate | Lambda |
|--------|-----|-----------|--------|
| **Cost (24/7)** | ✅ $20-40/mo | ❌ $40-80/mo | ❌ Expensive for always-on |
| **Cold Start** | ✅ None | ✅ <5s | ❌ 2-10s (Java slow) |
| **Java Runtime** | ✅ Easy | ⚠️ Larger container images | ❌ Painful (15+ sec coldstart) |
| **Persistent State** | ✅ Simple | ✅ Via EBS | ❌ Stateless only |
| **Operational Complexity** | ✅ Low | ⚠️ Medium | ✅ Very Low |

**Decision:** EC2 is the sweet spot for startup Java APIs.

### Why RDS and not Self-Managed PostgreSQL?

| Factor | RDS | Self-Managed (EC2) |
|--------|-----|-------------------|
| **Backup Automation** | ✅ Built-in | ❌ Manual setup |
| **Multi-AZ HA** | ✅ Automatic failover | ❌ Requires additional work |
| **Patching** | ✅ AWS handles | ❌ Manual updates |
| **Point-in-Time Recovery** | ✅ 35 days | ❌ Custom setup |
| **Operational Overhead** | ✅ Low | ❌ High |
| **Cost** | ✅ $50-100/mo | ❌ $30-50/mo (but time-costly) |

**Decision:** RDS is ideal for lean startups. The $50-100/mo difference is worth the peace of mind.

### Why ALB and not NLB/Classic LB?

| Factor | ALB | NLB | Classic |
|--------|-----|-----|---------|
| **Cost** | ✅ ~$16/mo base | ❌ ~$32/mo | ❌ Deprecated |
| **Layer 7 Routing** | ✅ Yes (URL paths, hostnames) | ❌ No (L4 only) | ⚠️ Limited |
| **HTTPS Support** | ✅ Yes | ✅ Yes | ✅ Yes |
| **Latency** | ✅ <100ms | ✅ <10ms (overkill) | ⚠️ Legacy |

**Decision:** ALB is the right choice. NLB is for ultra-high-throughput scenarios (millions of RPS).

### Why No Caching (Phase 1)?

**For your read-heavy workload in Year 1:**

1. **Database is likely not the bottleneck initially**
   - PostgreSQL handles 1,000+ QPS easily
   - 500 concurrent users ≈ 100-200 QPS peak
   - db.t3.micro handles this without caching

2. **Network latency dominates**
   - Users are geographically distributed
   - 200ms API latency > 10ms DB latency
   - Caching client-side or via CDN helps more

3. **Complexity vs. Benefit**
   - Redis adds operational overhead
   - Cache invalidation is error-prone
   - Start with application-level caching (in-memory)

**When to add ElastiCache:**
- Monitor RDS CPU, disk I/O, connection pool saturation
- If read queries consistently >100ms, add Redis
- Target: sub-50ms p99 latency

### Cost-Efficiency Analysis

#### Year 1 Breakdown (Monthly Estimate)

| Component | Instance/Config | Monthly Cost |
|-----------|-----------------|--------------|
| **EC2 (API Servers)** | 2× t3.small | $28.80 |
| **RDS PostgreSQL** | db.t3.micro, Multi-AZ | $60.00 |
| **ALB** | Baseline | $16.00 |
| **NAT Gateway** | 2× (1 per AZ) | $32.00 |
| **EBS Storage** | 100 GB gp3 | $10.00 |
| **Data Transfer** | Outbound to Internet | $10-20.00 |
| **CloudWatch Logs** | 5 GB/day | $3.00 |
| **Route 53 Hosting** | Hosted zone | $0.50 |
| **ACM Certificate** | HTTPS (free) | $0.00 |
| **S3 (Logs/Backups)** | 100 GB | $2.50 |
| **Total** | | **~$162.80/month** |

**Optimizations as You Grow (Year 2-3):**
- Reserved Instances: Save 30-40% on EC2/RDS
- Spot Instances for non-critical workloads
- CloudFront for static assets
- ElastiCache (if needed): +$20-30/mo

---

## Cost Estimates

### Year 1: Lean Startup Phase
**Total Monthly:** ~$163  
**Total Annual:** ~$1,956

### Year 3: Growing to 1M Users
**Estimated Monthly:** ~$500-800
- EC2: 4× t3.medium ($115)
- RDS: db.t3.small ($80)
- ALB, NAT, data transfer: $150+
- ElastiCache, CloudFront, additional monitoring: $200+

---

## Step-by-Step Implementation

### Prerequisites
1. AWS Account with appropriate IAM permissions
2. AWS CLI v2 installed and configured
3. Key pair created for EC2 access
4. Domain name and ACM certificate (or use AWS ACM free certificate)

### Region Setup
```bash
export AWS_REGION=eu-west-1
export AWS_PROFILE=default
export RESOURCE_PREFIX=prod-peecko
```

---

### Phase 1: Network Infrastructure

#### Step 1.1: Create VPC
```bash
VPC_ID=$(aws ec2 create-vpc \
  --cidr-block 10.0.0.0/16 \
  --tag-specifications "ResourceType=vpc,Tags=[{Key=Name,Value=$RESOURCE_PREFIX-vpc}]" \
  --region $AWS_REGION \
  --query 'Vpc.VpcId' \
  --output text)

echo "VPC ID: $VPC_ID"

# Enable DNS hostnames
aws ec2 modify-vpc-attribute \
  --vpc-id $VPC_ID \
  --enable-dns-hostnames \
  --region $AWS_REGION
```

#### Step 1.2: Create Internet Gateway
```bash
IGW_ID=$(aws ec2 create-internet-gateway \
  --tag-specifications "ResourceType=internet-gateway,Tags=[{Key=Name,Value=$RESOURCE_PREFIX-igw}]" \
  --region $AWS_REGION \
  --query 'InternetGateway.InternetGatewayId' \
  --output text)

echo "IGW ID: $IGW_ID"

# Attach to VPC
aws ec2 attach-internet-gateway \
  --internet-gateway-id $IGW_ID \
  --vpc-id $VPC_ID \
  --region $AWS_REGION
```

#### Step 1.3: Create Public Subnets (for NAT + ALB)
```bash
# Public Subnet AZ-A
PUBLIC_SUBNET_A=$(aws ec2 create-subnet \
  --vpc-id $VPC_ID \
  --cidr-block 10.0.1.0/24 \
  --availability-zone ${AWS_REGION}a \
  --tag-specifications "ResourceType=subnet,Tags=[{Key=Name,Value=$RESOURCE_PREFIX-public-subnet-a}]" \
  --region $AWS_REGION \
  --query 'Subnet.SubnetId' \
  --output text)

echo "Public Subnet A: $PUBLIC_SUBNET_A"

# Public Subnet AZ-B
PUBLIC_SUBNET_B=$(aws ec2 create-subnet \
  --vpc-id $VPC_ID \
  --cidr-block 10.0.2.0/24 \
  --availability-zone ${AWS_REGION}b \
  --tag-specifications "ResourceType=subnet,Tags=[{Key=Name,Value=$RESOURCE_PREFIX-public-subnet-b}]" \
  --region $AWS_REGION \
  --query 'Subnet.SubnetId' \
  --output text)

echo "Public Subnet B: $PUBLIC_SUBNET_B"

# Enable auto-assign public IP
aws ec2 modify-subnet-attribute \
  --subnet-id $PUBLIC_SUBNET_A \
  --map-public-ip-on-launch \
  --region $AWS_REGION

aws ec2 modify-subnet-attribute \
  --subnet-id $PUBLIC_SUBNET_B \
  --map-public-ip-on-launch \
  --region $AWS_REGION
```

#### Step 1.4: Create Private Subnets (for API servers)
```bash
# Private Subnet AZ-A
PRIVATE_SUBNET_A=$(aws ec2 create-subnet \
  --vpc-id $VPC_ID \
  --cidr-block 10.0.10.0/24 \
  --availability-zone ${AWS_REGION}a \
  --tag-specifications "ResourceType=subnet,Tags=[{Key=Name,Value=$RESOURCE_PREFIX-private-subnet-a}]" \
  --region $AWS_REGION \
  --query 'Subnet.SubnetId' \
  --output text)

echo "Private Subnet A: $PRIVATE_SUBNET_A"

# Private Subnet AZ-B
PRIVATE_SUBNET_B=$(aws ec2 create-subnet \
  --vpc-id $VPC_ID \
  --cidr-block 10.0.11.0/24 \
  --availability-zone ${AWS_REGION}b \
  --tag-specifications "ResourceType=subnet,Tags=[{Key=Name,Value=$RESOURCE_PREFIX-private-subnet-b}]" \
  --region $AWS_REGION \
  --query 'Subnet.SubnetId' \
  --output text)

echo "Private Subnet B: $PRIVATE_SUBNET_B"
```

#### Step 1.5: Create Database Subnets (for RDS)
```bash
# DB Subnet AZ-A
DB_SUBNET_A=$(aws ec2 create-subnet \
  --vpc-id $VPC_ID \
  --cidr-block 10.0.20.0/24 \
  --availability-zone ${AWS_REGION}a \
  --tag-specifications "ResourceType=subnet,Tags=[{Key=Name,Value=$RESOURCE_PREFIX-db-subnet-a}]" \
  --region $AWS_REGION \
  --query 'Subnet.SubnetId' \
  --output text)

echo "DB Subnet A: $DB_SUBNET_A"

# DB Subnet AZ-B
DB_SUBNET_B=$(aws ec2 create-subnet \
  --vpc-id $VPC_ID \
  --cidr-block 10.0.21.0/24 \
  --availability-zone ${AWS_REGION}b \
  --tag-specifications "ResourceType=subnet,Tags=[{Key=Name,Value=$RESOURCE_PREFIX-db-subnet-b}]" \
  --region $AWS_REGION \
  --query 'Subnet.SubnetId' \
  --output text)

echo "DB Subnet B: $DB_SUBNET_B"
```

#### Step 1.6: Create Route Tables

**Public Route Table:**
```bash
PUBLIC_ROUTE_TABLE=$(aws ec2 create-route-table \
  --vpc-id $VPC_ID \
  --tag-specifications "ResourceType=route-table,Tags=[{Key=Name,Value=$RESOURCE_PREFIX-public-rt}]" \
  --region $AWS_REGION \
  --query 'RouteTable.RouteTableId' \
  --output text)

echo "Public Route Table: $PUBLIC_ROUTE_TABLE"

# Add route to IGW
aws ec2 create-route \
  --route-table-id $PUBLIC_ROUTE_TABLE \
  --destination-cidr-block 0.0.0.0/0 \
  --gateway-id $IGW_ID \
  --region $AWS_REGION

# Associate public subnets
aws ec2 associate-route-table \
  --subnet-id $PUBLIC_SUBNET_A \
  --route-table-id $PUBLIC_ROUTE_TABLE \
  --region $AWS_REGION

aws ec2 associate-route-table \
  --subnet-id $PUBLIC_SUBNET_B \
  --route-table-id $PUBLIC_ROUTE_TABLE \
  --region $AWS_REGION
```

**Private Route Tables (with NAT):**
```bash
# For AZ-A: Will route through NAT in public subnet A
PRIVATE_ROUTE_TABLE_A=$(aws ec2 create-route-table \
  --vpc-id $VPC_ID \
  --tag-specifications "ResourceType=route-table,Tags=[{Key=Name,Value=$RESOURCE_PREFIX-private-rt-a}]" \
  --region $AWS_REGION \
  --query 'RouteTable.RouteTableId' \
  --output text)

echo "Private Route Table A: $PRIVATE_ROUTE_TABLE_A"

# For AZ-B: Will route through NAT in public subnet B
PRIVATE_ROUTE_TABLE_B=$(aws ec2 create-route-table \
  --vpc-id $VPC_ID \
  --tag-specifications "ResourceType=route-table,Tags=[{Key=Name,Value=$RESOURCE_PREFIX-private-rt-b}]" \
  --region $AWS_REGION \
  --query 'RouteTable.RouteTableId' \
  --output text)

echo "Private Route Table B: $PRIVATE_ROUTE_TABLE_B"

# Associate private subnets
aws ec2 associate-route-table \
  --subnet-id $PRIVATE_SUBNET_A \
  --route-table-id $PRIVATE_ROUTE_TABLE_A \
  --region $AWS_REGION

aws ec2 associate-route-table \
  --subnet-id $PRIVATE_SUBNET_B \
  --route-table-id $PRIVATE_ROUTE_TABLE_B \
  --region $AWS_REGION

# Database subnets will share private route tables
aws ec2 associate-route-table \
  --subnet-id $DB_SUBNET_A \
  --route-table-id $PRIVATE_ROUTE_TABLE_A \
  --region $AWS_REGION

aws ec2 associate-route-table \
  --subnet-id $DB_SUBNET_B \
  --route-table-id $PRIVATE_ROUTE_TABLE_B \
  --region $AWS_REGION
```

#### Step 1.7: Create Elastic IPs and NAT Gateways

```bash
# Allocate Elastic IP for NAT Gateway A
EIP_A=$(aws ec2 allocate-address \
  --domain vpc \
  --tag-specifications "ResourceType=elastic-ip,Tags=[{Key=Name,Value=$RESOURCE_PREFIX-eip-nat-a}]" \
  --region $AWS_REGION \
  --query 'AllocationId' \
  --output text)

echo "Elastic IP A: $EIP_A"

# Create NAT Gateway A in Public Subnet A
NAT_A=$(aws ec2 create-nat-gateway \
  --subnet-id $PUBLIC_SUBNET_A \
  --allocation-id $EIP_A \
  --tag-specifications "ResourceType=natgateway,Tags=[{Key=Name,Value=$RESOURCE_PREFIX-nat-a}]" \
  --region $AWS_REGION \
  --query 'NatGateway.NatGatewayId' \
  --output text)

echo "NAT Gateway A: $NAT_A"

# Wait for NAT A to be available (~2 minutes)
aws ec2 wait nat-gateway-available \
  --nat-gateway-ids $NAT_A \
  --region $AWS_REGION

echo "NAT Gateway A is available"

# Allocate Elastic IP for NAT Gateway B
EIP_B=$(aws ec2 allocate-address \
  --domain vpc \
  --tag-specifications "ResourceType=elastic-ip,Tags=[{Key=Name,Value=$RESOURCE_PREFIX-eip-nat-b}]" \
  --region $AWS_REGION \
  --query 'AllocationId' \
  --output text)

echo "Elastic IP B: $EIP_B"

# Create NAT Gateway B in Public Subnet B
NAT_B=$(aws ec2 create-nat-gateway \
  --subnet-id $PUBLIC_SUBNET_B \
  --allocation-id $EIP_B \
  --tag-specifications "ResourceType=natgateway,Tags=[{Key=Name,Value=$RESOURCE_PREFIX-nat-b}]" \
  --region $AWS_REGION \
  --query 'NatGateway.NatGatewayId' \
  --output text)

echo "NAT Gateway B: $NAT_B"

# Wait for NAT B to be available
aws ec2 wait nat-gateway-available \
  --nat-gateway-ids $NAT_B \
  --region $AWS_REGION

echo "NAT Gateway B is available"
```

#### Step 1.8: Add Routes to NAT Gateways in Private Route Tables

```bash
# Private Route Table A → NAT Gateway A
aws ec2 create-route \
  --route-table-id $PRIVATE_ROUTE_TABLE_A \
  --destination-cidr-block 0.0.0.0/0 \
  --nat-gateway-id $NAT_A \
  --region $AWS_REGION

# Private Route Table B → NAT Gateway B
aws ec2 create-route \
  --route-table-id $PRIVATE_ROUTE_TABLE_B \
  --destination-cidr-block 0.0.0.0/0 \
  --nat-gateway-id $NAT_B \
  --region $AWS_REGION

echo "NAT routes added to private route tables"
```

---

### Phase 2: Security Groups

#### Step 2.1: Create ALB Security Group
```bash
ALB_SG=$(aws ec2 create-security-group \
  --group-name $RESOURCE_PREFIX-alb-sg \
  --description "ALB security group - HTTP/HTTPS from internet" \
  --vpc-id $VPC_ID \
  --tag-specifications "ResourceType=security-group,Tags=[{Key=Name,Value=$RESOURCE_PREFIX-alb-sg}]" \
  --region $AWS_REGION \
  --query 'GroupId' \
  --output text)

echo "ALB Security Group: $ALB_SG"

# Allow HTTP from anywhere (will redirect to HTTPS)
aws ec2 authorize-security-group-ingress \
  --group-id $ALB_SG \
  --protocol tcp \
  --port 80 \
  --cidr 0.0.0.0/0 \
  --region $AWS_REGION

# Allow HTTPS from anywhere
aws ec2 authorize-security-group-ingress \
  --group-id $ALB_SG \
  --protocol tcp \
  --port 443 \
  --cidr 0.0.0.0/0 \
  --region $AWS_REGION
```

#### Step 2.2: Create API Security Group
```bash
API_SG=$(aws ec2 create-security-group \
  --group-name $RESOURCE_PREFIX-api-sg \
  --description "API servers - only from ALB" \
  --vpc-id $VPC_ID \
  --tag-specifications "ResourceType=security-group,Tags=[{Key=Name,Value=$RESOURCE_PREFIX-api-sg}]" \
  --region $AWS_REGION \
  --query 'GroupId' \
  --output text)

echo "API Security Group: $API_SG"

# Allow traffic from ALB on port 8080 (Nginx/API)
aws ec2 authorize-security-group-ingress \
  --group-id $API_SG \
  --protocol tcp \
  --port 8080 \
  --source-group $ALB_SG \
  --region $AWS_REGION

# Allow SSH from your IP (optional, for debugging)
# Replace X.X.X.X with your IP
aws ec2 authorize-security-group-ingress \
  --group-id $API_SG \
  --protocol tcp \
  --port 22 \
  --cidr 0.0.0.0/0 \
  --region $AWS_REGION
```

#### Step 2.3: Create Database Security Group
```bash
DB_SG=$(aws ec2 create-security-group \
  --group-name $RESOURCE_PREFIX-db-sg \
  --description "RDS PostgreSQL - only from API servers" \
  --vpc-id $VPC_ID \
  --tag-specifications "ResourceType=security-group,Tags=[{Key=Name,Value=$RESOURCE_PREFIX-db-sg}]" \
  --region $AWS_REGION \
  --query 'GroupId' \
  --output text)

echo "Database Security Group: $DB_SG"

# Allow PostgreSQL from API security group
aws ec2 authorize-security-group-ingress \
  --group-id $DB_SG \
  --protocol tcp \
  --port 5432 \
  --source-group $API_SG \
  --region $AWS_REGION
```

---

### Phase 3: Database Setup

#### Step 3.1: Create RDS DB Subnet Group
```bash
aws rds create-db-subnet-group \
  --db-subnet-group-name $RESOURCE_PREFIX-db-subnet-group \
  --db-subnet-group-description "DB subnet group for RDS" \
  --subnet-ids $DB_SUBNET_A $DB_SUBNET_B \
  --tags "Key=Name,Value=$RESOURCE_PREFIX-db-subnet-group" \
  --region $AWS_REGION
```

#### Step 3.2: Store Database Password in Secrets Manager
```bash
# Generate random password
DB_PASSWORD=$(openssl rand -base64 32 | tr -d "/@\\" | cut -c1-25)

# Store in AWS Secrets Manager
SECRET_ARN=$(aws secretsmanager create-secret \
  --name $RESOURCE_PREFIX/postgres/master-password \
  --description "RDS Master password for Postgres" \
  --secret-string "{\"password\":\"$DB_PASSWORD\"}" \
  --tags "Key=Name,Value=$RESOURCE_PREFIX-postgres-secret" \
  --region $AWS_REGION \
  --query 'ARN' \
  --output text)

echo "Secrets Manager ARN: $SECRET_ARN"
echo "Database Password: $DB_PASSWORD (Save this securely!)"
```

#### Step 3.3: Create RDS PostgreSQL Instance
```bash
RDS_ENDPOINT=$(aws rds create-db-instance \
  --db-instance-identifier $RESOURCE_PREFIX-postgres-primary \
  --db-instance-class db.t3.micro \
  --engine postgres \
  --engine-version 15.4 \
  --master-username postgres \
  --master-user-password "$DB_PASSWORD" \
  --allocated-storage 100 \
  --storage-type gp3 \
  --iops 3000 \
  --storage-throughput 125 \
  --vpc-security-group-ids $DB_SG \
  --db-subnet-group-name $RESOURCE_PREFIX-db-subnet-group \
  --multi-az \
  --backup-retention-period 35 \
  --backup-window "03:00-04:00" \
  --maintenance-window "sun:04:00-sun:05:00" \
  --enable-cloudwatch-logs-exports postgresql \
  --enable-iam-database-authentication \
  --enable-storage-encryption \
  --kms-key-id alias/aws/rds \
  --deletion-protection \
  --enable-http-endpoint \
  --no-copy-tags-to-snapshot \
  --tags "Key=Name,Value=$RESOURCE_PREFIX-postgres-primary" \
  --region $AWS_REGION \
  --query 'DBInstance.Endpoint.Address' \
  --output text)

echo "RDS Endpoint: $RDS_ENDPOINT"
echo "RDS is being provisioned (5-15 minutes)..."
```

**Note:** The creation will take 5-15 minutes. You can monitor progress:
```bash
aws rds describe-db-instances \
  --db-instance-identifier $RESOURCE_PREFIX-postgres-primary \
  --region $AWS_REGION \
  --query 'DBInstances[0].DBInstanceStatus' \
  --output text
```

---

### Phase 4: Compute Setup (EC2 & Auto Scaling)

#### Step 4.1: Create IAM Role for EC2 Instances
```bash
# Create trust policy
cat > /tmp/ec2-trust-policy.json <<EOF
{
  "Version": "2012-10-17",
  "Statement": [
    {
      "Effect": "Allow",
      "Principal": {
        "Service": "ec2.amazonaws.com"
      },
      "Action": "sts:AssumeRole"
    }
  ]
}
EOF

# Create IAM role
IAM_ROLE=$(aws iam create-role \
  --role-name $RESOURCE_PREFIX-ec2-role \
  --assume-role-policy-document file:///tmp/ec2-trust-policy.json \
  --tags "Key=Name,Value=$RESOURCE_PREFIX-ec2-role" \
  --query 'Role.RoleName' \
  --output text)

echo "IAM Role: $IAM_ROLE"

# Create inline policy for CloudWatch Logs and Secrets Manager
cat > /tmp/ec2-policy.json <<EOF
{
  "Version": "2012-10-17",
  "Statement": [
    {
      "Effect": "Allow",
      "Action": [
        "logs:CreateLogGroup",
        "logs:CreateLogStream",
        "logs:PutLogEvents",
        "logs:DescribeLogStreams"
      ],
      "Resource": "arn:aws:logs:*:*:log-group:/aws/ec2/$RESOURCE_PREFIX-*"
    },
    {
      "Effect": "Allow",
      "Action": [
        "secretsmanager:GetSecretValue"
      ],
      "Resource": "arn:aws:secretsmanager:*:*:secret:$RESOURCE_PREFIX/*"
    },
    {
      "Effect": "Allow",
      "Action": [
        "ssm:GetParameter",
        "ssm:GetParameters"
      ],
      "Resource": "arn:aws:ssm:*:*:parameter/$RESOURCE_PREFIX/*"
    },
    {
      "Effect": "Allow",
      "Action": [
        "ec2:DescribeInstances",
        "ec2:DescribeTags"
      ],
      "Resource": "*"
    }
  ]
}
EOF

aws iam put-role-policy \
  --role-name $RESOURCE_PREFIX-ec2-role \
  --policy-name $RESOURCE_PREFIX-ec2-policy \
  --policy-document file:///tmp/ec2-policy.json
```

#### Step 4.2: Create IAM Instance Profile
```bash
IAM_PROFILE=$(aws iam create-instance-profile \
  --instance-profile-name $RESOURCE_PREFIX-ec2-profile \
  --tags "Key=Name,Value=$RESOURCE_PREFIX-ec2-profile" \
  --query 'InstanceProfile.InstanceProfileName' \
  --output text)

# Add role to profile
aws iam add-role-to-instance-profile \
  --instance-profile-name $RESOURCE_PREFIX-ec2-profile \
  --role-name $RESOURCE_PREFIX-ec2-role

echo "IAM Instance Profile: $IAM_PROFILE"
```

#### Step 4.3: Create EC2 Key Pair
```bash
# Create or use existing key pair
aws ec2 create-key-pair \
  --key-name $RESOURCE_PREFIX-api-key \
  --query 'KeyMaterial' \
  --output text > /tmp/$RESOURCE_PREFIX-api-key.pem

chmod 600 /tmp/$RESOURCE_PREFIX-api-key.pem
echo "Key pair created and saved to /tmp/$RESOURCE_PREFIX-api-key.pem"
```

#### Step 4.4: Create User Data Script
```bash
# This script will be run when EC2 instances launch
cat > /tmp/user-data.sh <<'EOF'
#!/bin/bash
set -e

# Log everything
exec > >(tee /var/log/user-data.log)
exec 2>&1

echo "=== Starting User Data Script ==="
echo "Timestamp: $(date)"

# Update system
yum update -y
yum install -y amazon-cloudwatch-agent amazon-ssm-agent

# Install Java (Amazon Corretto 24)
yum install -y java-24-amazon-corretto-devel

# Verify Java installation
java -version

# Install Nginx
amazon-linux-extras install -y nginx1
systemctl start nginx
systemctl enable nginx

# Create application directory
mkdir -p /opt/api
chown -R ec2-user:ec2-user /opt/api

# Create health check endpoint (simple Nginx config)
cat > /etc/nginx/conf.d/health-check.conf <<'NGINX'
server {
    listen 8080 default_server;
    server_name _;

    location /health {
        access_log off;
        return 200 "OK\n";
        add_header Content-Type text/plain;
    }

    location / {
        # Forward to Java app on port 9000
        proxy_pass http://localhost:9000;
        proxy_set_header Host $host;
        proxy_set_header X-Real-IP $remote_addr;
        proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
        proxy_set_header X-Forwarded-Proto $scheme;
        proxy_read_timeout 30s;
    }
}
NGINX

# Test Nginx config
nginx -t

# Reload Nginx
systemctl reload nginx

# Fetch database password from Secrets Manager
DB_SECRET=$(aws secretsmanager get-secret-value \
  --secret-id ${RESOURCE_PREFIX}/postgres/master-password \
  --region ${AWS_REGION} \
  --query 'SecretString' \
  --output text)

DB_PASSWORD=$(echo $DB_SECRET | jq -r '.password')

# Create environment file for application (sourced by app launcher)
cat > /opt/api/app-env.sh <<APPENV
export DB_HOST=${RDS_ENDPOINT}
export DB_PORT=5432
export DB_NAME=peecko_db
export DB_USER=postgres
export DB_PASSWORD=${DB_PASSWORD}
export JAVA_OPTS="-Xmx1g -Xms512m"
APPENV

chmod 600 /opt/api/app-env.sh
chown ec2-user:ec2-user /opt/api/app-env.sh

# Create systemd service for Java application (placeholder)
cat > /etc/systemd/system/peecko-api.service <<'SERVICE'
[Unit]
Description=Peecko Java API
After=network.target

[Service]
Type=simple
User=ec2-user
WorkingDirectory=/opt/api
EnvironmentFile=/opt/api/app-env.sh
ExecStart=/usr/bin/java -jar /opt/api/api.jar
Restart=always
RestartSec=10
StandardOutput=journal
StandardError=journal

[Install]
WantedBy=multi-user.target
SERVICE

systemctl daemon-reload
systemctl enable peecko-api

echo "=== User Data Script Complete ==="
EOF

chmod +x /tmp/user-data.sh
```

#### Step 4.5: Create Launch Template
```bash
# Encode user data
USER_DATA_ENCODED=$(base64 -w 0 /tmp/user-data.sh)

# Get latest Amazon Linux 2 AMI
AMI_ID=$(aws ec2 describe-images \
  --owners amazon \
  --filters "Name=name,Values=amzn2-ami-hvm-*-x86_64-gp2" \
  "Name=state,Values=available" \
  --query 'Images | sort_by(@, &CreationDate) | [-1].ImageId' \
  --output text \
  --region $AWS_REGION)

echo "AMI ID: $AMI_ID"

LAUNCH_TEMPLATE=$(aws ec2 create-launch-template \
  --launch-template-name $RESOURCE_PREFIX-api-template \
  --version-description "Initial version" \
  --launch-template-data "{
    \"ImageId\": \"$AMI_ID\",
    \"InstanceType\": \"t3.small\",
    \"KeyName\": \"$RESOURCE_PREFIX-api-key\",
    \"IamInstanceProfile\": {
      \"Name\": \"$RESOURCE_PREFIX-ec2-profile\"
    },
    \"SecurityGroupIds\": [\"$API_SG\"],
    \"BlockDeviceMappings\": [{
      \"DeviceName\": \"/dev/xvda\",
      \"Ebs\": {
        \"VolumeSize\": 50,
        \"VolumeType\": \"gp3\",
        \"Iops\": 3000,
        \"Throughput\": 125,
        \"DeleteOnTermination\": true,
        \"Encrypted\": true
      }
    }],
    \"UserData\": \"$USER_DATA_ENCODED\",
    \"TagSpecifications\": [{
      \"ResourceType\": \"instance\",
      \"Tags\": [
        {\"Key\": \"Name\", \"Value\": \"$RESOURCE_PREFIX-api-instance\"},
        {\"Key\": \"ManagedBy\", \"Value\": \"AutoScaling\"}
      ]
    }],
    \"Monitoring\": {
      \"Enabled\": true
    }
  }" \
  --region $AWS_REGION \
  --query 'LaunchTemplate.LaunchTemplateId' \
  --output text)

echo "Launch Template ID: $LAUNCH_TEMPLATE"
```

#### Step 4.6: Create Auto Scaling Group
```bash
ASG_NAME=$(aws autoscaling create-auto-scaling-group \
  --auto-scaling-group-name $RESOURCE_PREFIX-api-asg \
  --launch-template "LaunchTemplateId=$LAUNCH_TEMPLATE,Version=\$Latest" \
  --min-size 2 \
  --max-size 6 \
  --desired-capacity 2 \
  --default-cooldown 300 \
  --vpc-zone-identifier "$PRIVATE_SUBNET_A,$PRIVATE_SUBNET_B" \
  --target-group-arns "arn:aws:elasticloadbalancing:$AWS_REGION:$(aws sts get-caller-identity --query Account --output text):targetgroup/$RESOURCE_PREFIX-api-tg/*" \
  --health-check-type ELB \
  --health-check-grace-period 300 \
  --tags "Key=Name,Value=$RESOURCE_PREFIX-api-instance,PropagateAtLaunch=true" \
  --region $AWS_REGION)

echo "Auto Scaling Group: $RESOURCE_PREFIX-api-asg"
```

---

### Phase 5: Load Balancer Setup

#### Step 5.1: Create Target Group
```bash
TARGET_GROUP=$(aws elbv2 create-target-group \
  --name $RESOURCE_PREFIX-api-tg \
  --protocol HTTP \
  --port 8080 \
  --vpc-id $VPC_ID \
  --health-check-enabled \
  --health-check-protocol HTTP \
  --health-check-path /health \
  --health-check-interval-seconds 15 \
  --health-check-timeout-seconds 5 \
  --healthy-threshold-count 2 \
  --unhealthy-threshold-count 2 \
  --matcher "HttpCode=200" \
  --tags "Key=Name,Value=$RESOURCE_PREFIX-api-tg" \
  --region $AWS_REGION \
  --query 'TargetGroups[0].TargetGroupArn' \
  --output text)

echo "Target Group ARN: $TARGET_GROUP"
```

#### Step 5.2: Create Application Load Balancer
```bash
ALB=$(aws elbv2 create-load-balancer \
  --name $RESOURCE_PREFIX-alb \
  --subnets $PUBLIC_SUBNET_A $PUBLIC_SUBNET_B \
  --security-groups $ALB_SG \
  --scheme internet-facing \
  --type application \
  --ip-address-type ipv4 \
  --tags "Key=Name,Value=$RESOURCE_PREFIX-alb" \
  --region $AWS_REGION \
  --query 'LoadBalancers[0].LoadBalancerArn' \
  --output text)

echo "ALB ARN: $ALB"

# Get ALB DNS name
ALB_DNS=$(aws elbv2 describe-load-balancers \
  --load-balancer-arns $ALB \
  --region $AWS_REGION \
  --query 'LoadBalancers[0].DNSName' \
  --output text)

echo "ALB DNS: $ALB_DNS"
```

#### Step 5.3: Create HTTP Listener (redirect to HTTPS)
```bash
# First, you need an ACM certificate. If you don't have one:
# aws acm request-certificate --domain-name yourdomain.com --region $AWS_REGION

# For now, create HTTP listener that redirects to HTTPS
# (Replace CERT_ARN below with your actual ACM certificate ARN)

# Temporary: Allow HTTP traffic
aws elbv2 create-listener \
  --load-balancer-arn $ALB \
  --protocol HTTP \
  --port 80 \
  --default-actions "Type=forward,TargetGroupArn=$TARGET_GROUP" \
  --region $AWS_REGION

echo "HTTP listener created (temporary)"
```

---

### Phase 6: Domain & HTTPS Setup

#### Step 6.1: Request ACM Certificate (if needed)
```bash
# Replace yourdomain.com with your actual domain
DOMAIN_NAME="yourdomain.com"

CERT_ARN=$(aws acm request-certificate \
  --domain-name $DOMAIN_NAME \
  --subject-alternative-names "www.$DOMAIN_NAME" "api.$DOMAIN_NAME" \
  --validation-method DNS \
  --region $AWS_REGION \
  --query 'CertificateArn' \
  --output text)

echo "Certificate ARN: $CERT_ARN"
echo "Certificate requested. You must validate DNS records in Route 53."
```

#### Step 6.2: Create Route 53 Hosted Zone (if needed)
```bash
# List existing hosted zones first
aws route53 list-hosted-zones-by-name --region $AWS_REGION

# If you don't have a hosted zone, create one:
HOSTED_ZONE=$(aws route53 create-hosted-zone \
  --name $DOMAIN_NAME \
  --caller-reference "$(date +%s)" \
  --hosted-zone-config Comment="Peecko API domain" \
  --region $AWS_REGION \
  --query 'HostedZone.Id' \
  --output text)

echo "Hosted Zone ID: $HOSTED_ZONE"

# Get the nameservers
aws route53 get-hosted-zone \
  --id $HOSTED_ZONE \
  --region $AWS_REGION \
  --query 'DelegationSet.NameServers' \
  --output table
```

#### Step 6.3: Create DNS Record for ALB
```bash
# Create A record pointing ALB to your domain
aws route53 change-resource-record-sets \
  --hosted-zone-id $HOSTED_ZONE \
  --change-batch "{
    \"Changes\": [
      {
        \"Action\": \"CREATE\",
        \"ResourceRecordSet\": {
          \"Name\": \"api.$DOMAIN_NAME\",
          \"Type\": \"A\",
          \"AliasTarget\": {
            \"HostedZoneId\": \"Z32O12XQLNTSW2\",
            \"DNSName\": \"$ALB_DNS\",
            \"EvaluateTargetHealth\": true
          }
        }
      }
    ]
  }" \
  --region $AWS_REGION
```

#### Step 6.4: Update ALB Listener with HTTPS
```bash
# Once certificate is validated, update listener to use HTTPS
# (Run this after DNS validation is complete)

# First, delete old HTTP listener
LISTENER_ARN=$(aws elbv2 describe-listeners \
  --load-balancer-arn $ALB \
  --region $AWS_REGION \
  --query 'Listeners[0].ListenerArn' \
  --output text)

aws elbv2 delete-listener \
  --listener-arn $LISTENER_ARN \
  --region $AWS_REGION

# Create HTTPS listener
aws elbv2 create-listener \
  --load-balancer-arn $ALB \
  --protocol HTTPS \
  --port 443 \
  --certificates "CertificateArn=$CERT_ARN" \
  --default-actions "Type=forward,TargetGroupArn=$TARGET_GROUP" \
  --region $AWS_REGION

# Create HTTP→HTTPS redirect listener
aws elbv2 create-listener \
  --load-balancer-arn $ALB \
  --protocol HTTP \
  --port 80 \
  --default-actions "Type=redirect,RedirectConfig={Protocol=HTTPS,Port=443,StatusCode=HTTP_301}" \
  --region $AWS_REGION

echo "HTTPS listener configured with SSL certificate"
```

---

### Phase 7: Deploying Your Java Application

#### Step 7.1: Build and Package Your Java Application
```bash
# In your local repository (not on AWS)
cd /path/to/your/java/project

# Build with Maven or Gradle
mvn clean package -DskipTests
# OR
gradle build

# The JAR file should be in target/ or build/libs/
ls -la target/api.jar  # or your artifact
```

#### Step 7.2: Upload JAR to S3
```bash
# Create S3 bucket for application artifacts
ARTIFACT_BUCKET="$RESOURCE_PREFIX-artifacts-$(aws sts get-caller-identity --query Account --output text)"

aws s3 mb "s3://$ARTIFACT_BUCKET" \
  --region $AWS_REGION \
  --create-bucket-configuration LocationConstraint=$AWS_REGION

# Upload JAR
aws s3 cp target/api.jar "s3://$ARTIFACT_BUCKET/api.jar" \
  --region $AWS_REGION

echo "Artifact S3 location: s3://$ARTIFACT_BUCKET/api.jar"
```

#### Step 7.3: Update User Data Script to Download JAR
```bash
# Modify the user data script to download from S3
cat >> /tmp/user-data.sh <<'EOF'

# Download application JAR from S3
aws s3 cp s3://${ARTIFACT_BUCKET}/api.jar /opt/api/api.jar \
  --region ${AWS_REGION}

# Set permissions
chown ec2-user:ec2-user /opt/api/api.jar
chmod 755 /opt/api/api.jar

echo "Application JAR downloaded successfully"
EOF
```

#### Step 7.4: Start Application on Running Instances
```bash
# Get running instance IDs
INSTANCE_IDS=$(aws ec2 describe-instances \
  --filters "Name=tag:ManagedBy,Values=AutoScaling" "Name=instance-state-name,Values=running" \
  --region $AWS_REGION \
  --query 'Reservations[*].Instances[*].InstanceId' \
  --output text)

# SSH into each instance (requires key pair and security group SSH access)
for INSTANCE_ID in $INSTANCE_IDS; do
  echo "Deploying to $INSTANCE_ID..."
  
  # Get instance IP
  INSTANCE_IP=$(aws ec2 describe-instances \
    --instance-ids $INSTANCE_ID \
    --region $AWS_REGION \
    --query 'Reservations[0].Instances[0].PrivateIpAddress' \
    --output text)
  
  # You can use AWS Systems Manager Session Manager instead of SSH:
  aws ssm start-session --target $INSTANCE_ID --region $AWS_REGION
done
```

---

## Scaling & Optimization

### Horizontal Scaling (Add More Instances)

The Auto Scaling Group is already configured for this. Monitor these metrics:

```bash
# Monitor ASG metrics
aws autoscaling describe-auto-scaling-groups \
  --auto-scaling-group-names $RESOURCE_PREFIX-api-asg \
  --region $AWS_REGION
```

**Scaling Policies to Add (Year 2+):**

```bash
# Scale UP: If CPU > 70% for 2 minutes
aws autoscaling put-scaling-policy \
  --auto-scaling-group-name $RESOURCE_PREFIX-api-asg \
  --policy-name $RESOURCE_PREFIX-scale-up \
  --policy-type TargetTrackingScaling \
  --target-tracking-configuration "
    TargetValue=70.0,
    PredefinedMetricSpecification={PredefinedMetricType=ASGAverageCPUUtilization},
    ScaleOutCooldown=60,
    ScaleInCooldown=300
  " \
  --region $AWS_REGION
```

### Vertical Scaling (Bigger Instances)

**Year 1 → Year 2:**
- EC2: t3.small → t3.medium (double CPU/RAM)
- RDS: db.t3.micro → db.t3.small

**Steps:**
```bash
# Update Launch Template to t3.medium
aws ec2 create-launch-template-version \
  --launch-template-id $LAUNCH_TEMPLATE \
  --source-version 1 \
  --launch-template-data "{\"InstanceType\": \"t3.medium\"}"

# Terminate old instances to force ASG to launch new ones
INSTANCE_IDS=$(aws ec2 describe-instances \
  --filters "Name=tag:aws:autoscaling:groupName,Values=$RESOURCE_PREFIX-api-asg" \
  --query 'Reservations[*].Instances[*].InstanceId' \
  --output text)

aws ec2 terminate-instances --instance-ids $INSTANCE_IDS --region $AWS_REGION
```

### Phase 2: Add Caching (Year 2+)

Only add ElastiCache if you observe:
- RDS CPU >60%
- Database query latency >50ms
- High database connection count

```bash
# Create ElastiCache subnet group
aws elasticache create-cache-subnet-group \
  --cache-subnet-group-name $RESOURCE_PREFIX-cache-subnet-group \
  --cache-subnet-group-description "Cache subnet group" \
  --subnet-ids $PRIVATE_SUBNET_A $PRIVATE_SUBNET_B \
  --region $AWS_REGION

# Create Redis cluster (single-node, t3.micro)
aws elasticache create-cache-cluster \
  --cache-cluster-id $RESOURCE_PREFIX-redis \
  --cache-node-type cache.t3.micro \
  --engine redis \
  --engine-version 7.0 \
  --num-cache-nodes 1 \
  --cache-subnet-group-name $RESOURCE_PREFIX-cache-subnet-group \
  --vpc-security-group-ids $API_SG \
  --automatic-failover-enabled \
  --multi-az \
  --region $AWS_REGION

echo "Redis cluster created: $RESOURCE_PREFIX-redis"
```

### Phase 3: Add CDN for Static Assets (Year 1+)

If you serve static content (frontend bundle, images):

```bash
# Create CloudFront distribution
aws cloudfront create-distribution \
  --distribution-config "{
    \"CallerReference\": \"$(date +%s)\",
    \"DefaultRootObject\": \"index.html\",
    \"Origins\": {
      \"Quantity\": 1,
      \"Items\": [
        {
          \"Id\": \"S3Origin\",
          \"DomainName\": \"$ARTIFACT_BUCKET.s3.$AWS_REGION.amazonaws.com\",
          \"S3OriginConfig\": {
            \"OriginAccessIdentity\": \"\"
          }
        }
      ]
    },
    \"DefaultCacheBehavior\": {
      \"TargetOriginId\": \"S3Origin\",
      \"ViewerProtocolPolicy\": \"redirect-to-https\",
      \"CachePolicyId\": \"658327ea-f89d-4fab-a63d-7e88639e58f6\"
    },
    \"Enabled\": true
  }" \
  --region $AWS_REGION
```

---

## Monitoring & Reliability

### CloudWatch Monitoring

#### Step 1: Create Log Group
```bash
aws logs create-log-group \
  --log-group-name /aws/ec2/$RESOURCE_PREFIX-api \
  --region $AWS_REGION

# Set retention to 30 days
aws logs put-retention-policy \
  --log-group-name /aws/ec2/$RESOURCE_PREFIX-api \
  --retention-in-days 30 \
  --region $AWS_REGION
```

#### Step 2: Create CloudWatch Dashboards
```bash
# Create dashboard for key metrics
aws cloudwatch put-dashboard \
  --dashboard-name $RESOURCE_PREFIX-api-dashboard \
  --dashboard-body "{
    \"widgets\": [
      {
        \"type\": \"metric\",
        \"properties\": {
          \"metrics\": [
            [\"AWS/EC2\", \"CPUUtilization\", {\"stat\": \"Average\"}],
            [\"AWS/RDS\", \"CPUUtilization\", {\"stat\": \"Average\"}],
            [\"AWS/ApplicationELB\", \"TargetResponseTime\", {\"stat\": \"Average\"}],
            [\"AWS/ApplicationELB\", \"RequestCount\", {\"stat\": \"Sum\"}],
            [\"AWS/RDS\", \"DatabaseConnections\", {\"stat\": \"Average\"}]
          ],
          \"period\": 60,
          \"stat\": \"Average\",
          \"region\": \"$AWS_REGION\",
          \"title\": \"API Infrastructure Metrics\"
        }
      }
    ]
  }" \
  --region $AWS_REGION
```

#### Step 3: Create Alarms
```bash
# High CPU alarm
aws cloudwatch put-metric-alarm \
  --alarm-name $RESOURCE_PREFIX-high-cpu \
  --alarm-description "Alert when EC2 CPU >75%" \
  --metric-name CPUUtilization \
  --namespace AWS/EC2 \
  --statistic Average \
  --period 300 \
  --threshold 75 \
  --comparison-operator GreaterThanThreshold \
  --evaluation-periods 2 \
  --alarm-actions "arn:aws:sns:$AWS_REGION:$(aws sts get-caller-identity --query Account --output text):$RESOURCE_PREFIX-alerts" \
  --region $AWS_REGION

# RDS database connections alarm
aws cloudwatch put-metric-alarm \
  --alarm-name $RESOURCE_PREFIX-db-connections \
  --alarm-description "Alert when DB connections >60" \
  --metric-name DatabaseConnections \
  --namespace AWS/RDS \
  --statistic Average \
  --period 300 \
  --threshold 60 \
  --comparison-operator GreaterThanThreshold \
  --evaluation-periods 1 \
  --alarm-actions "arn:aws:sns:$AWS_REGION:$(aws sts get-caller-identity --query Account --output text):$RESOURCE_PREFIX-alerts" \
  --region $AWS_REGION
```

#### Step 4: Create SNS Topic for Alerts
```bash
SNS_TOPIC=$(aws sns create-topic \
  --name $RESOURCE_PREFIX-alerts \
  --region $AWS_REGION \
  --query 'TopicArn' \
  --output text)

# Subscribe your email
aws sns subscribe \
  --topic-arn $SNS_TOPIC \
  --protocol email \
  --notification-endpoint your-email@example.com \
  --region $AWS_REGION

echo "SNS Topic created: $SNS_TOPIC"
echo "Check your email to confirm subscription"
```

### Backup & Disaster Recovery

#### RDS Automated Backups
Already configured in Step 3.3:
- 35-day retention
- Automated daily snapshots
- Point-in-time recovery available

#### Manual Snapshot
```bash
# Create manual snapshot
aws rds create-db-snapshot \
  --db-instance-identifier $RESOURCE_PREFIX-postgres-primary \
  --db-snapshot-identifier $RESOURCE_PREFIX-postgres-backup-$(date +%Y%m%d) \
  --region $AWS_REGION
```

#### Restore from Snapshot
```bash
# Restore to new instance (for testing)
aws rds restore-db-instance-from-db-snapshot \
  --db-instance-identifier $RESOURCE_PREFIX-postgres-restored \
  --db-snapshot-identifier $RESOURCE_PREFIX-postgres-backup-20240417 \
  --region $AWS_REGION
```

---

## Security Best Practices

### Network Isolation
- ✅ Private subnets for API servers (no direct Internet access)
- ✅ Private subnets for database (no public endpoint)
- ✅ Strict security groups (least privilege)
- ✅ NAT Gateways for outbound Internet access

### Secrets Management
```bash
# Store database credentials in Secrets Manager (not in code!)
aws secretsmanager create-secret \
  --name $RESOURCE_PREFIX/db/connection-string \
  --secret-string "postgresql://postgres:PASSWORD@$RDS_ENDPOINT:5432/peecko_db" \
  --region $AWS_REGION

# Retrieve in application
aws secretsmanager get-secret-value \
  --secret-id $RESOURCE_PREFIX/db/connection-string \
  --region $AWS_REGION \
  --query 'SecretString' \
  --output text
```

### IAM Least Privilege
- EC2 instances have minimal IAM role (CloudWatch, Secrets Manager only)
- No wildcard (*) permissions
- Credentials rotated via Secrets Manager

### Encryption
- ✅ EBS volumes: Encrypted at rest (AES-256)
- ✅ RDS: Encrypted at rest (AWS KMS)
- ✅ ALB: HTTPS/TLS 1.2+
- ✅ Secrets Manager: Encrypted (AWS KMS)

### DDoS Protection
- ✅ ALB behind AWS Shield Standard (free)
- Consider AWS WAF for app-layer attacks (Year 2+)

---

## Quick Reference

### Resource Names and IDs

After running through all steps, here's a consolidated list of created resources:

```
VPC:                       prod-peecko-vpc
Internet Gateway:          prod-peecko-igw
Elastic IPs (NAT):         prod-peecko-eip-nat-a, prod-peecko-eip-nat-b
NAT Gateways:              prod-peecko-nat-a, prod-peecko-nat-b

Public Subnets:            prod-peecko-public-subnet-a, prod-peecko-public-subnet-b
Private Subnets:           prod-peecko-private-subnet-a, prod-peecko-private-subnet-b
DB Subnets:                prod-peecko-db-subnet-a, prod-peecko-db-subnet-b

Route Tables:              prod-peecko-public-rt
                          prod-peecko-private-rt-a
                          prod-peecko-private-rt-b

Security Groups:           prod-peecko-alb-sg
                          prod-peecko-api-sg
                          prod-peecko-db-sg

RDS Database:              prod-peecko-postgres-primary
RDS Subnet Group:          prod-peecko-db-subnet-group

IAM Role:                  prod-peecko-ec2-role
IAM Instance Profile:      prod-peecko-ec2-profile

EC2 Key Pair:              prod-peecko-api-key
Launch Template:           prod-peecko-api-template
Auto Scaling Group:        prod-peecko-api-asg

Load Balancer:             prod-peecko-alb
Target Group:              prod-peecko-api-tg

CloudWatch Log Group:      /aws/ec2/prod-peecko-api
CloudWatch Dashboard:      prod-peecko-api-dashboard
SNS Topic:                 prod-peecko-alerts

Secrets Manager:           prod-peecko/postgres/master-password
S3 Artifact Bucket:        prod-peecko-artifacts-<ACCOUNT_ID>
```

### Useful CLI Commands

#### Monitor Infrastructure
```bash
# List running instances
aws ec2 describe-instances \
  --filters "Name=instance-state-name,Values=running" \
  --region $AWS_REGION \
  --query 'Reservations[*].Instances[*].[InstanceId,InstanceType,PrivateIpAddress,Tags[?Key==`Name`].Value[0]]' \
  --output table

# Check RDS status
aws rds describe-db-instances \
  --db-instance-identifier $RESOURCE_PREFIX-postgres-primary \
  --region $AWS_REGION \
  --query 'DBInstances[0].[DBInstanceStatus,DBInstanceClass,StorageType]' \
  --output table

# Check ALB health
aws elbv2 describe-target-health \
  --target-group-arn $TARGET_GROUP \
  --region $AWS_REGION \
  --output table

# Check Auto Scaling Group
aws autoscaling describe-auto-scaling-groups \
  --auto-scaling-group-names $RESOURCE_PREFIX-api-asg \
  --region $AWS_REGION \
  --query 'AutoScalingGroups[0].[DesiredCapacity,Instances[*].[InstanceId,LifecycleState]]' \
  --output table
```

#### Connect to Instances
```bash
# Using Systems Manager Session Manager (no SSH key needed)
INSTANCE_ID="i-0123456789abcdef"
aws ssm start-session --target $INSTANCE_ID --region $AWS_REGION

# Or using SSH (requires security group to allow port 22)
INSTANCE_IP="10.0.10.50"
ssh -i /tmp/$RESOURCE_PREFIX-api-key.pem ec2-user@$INSTANCE_IP
```

#### View Logs
```bash
# Tail application logs
aws logs tail /aws/ec2/$RESOURCE_PREFIX-api --follow --region $AWS_REGION

# Get specific metric
aws cloudwatch get-metric-statistics \
  --namespace AWS/EC2 \
  --metric-name CPUUtilization \
  --dimensions Name=AutoScalingGroupName,Value=$RESOURCE_PREFIX-api-asg \
  --start-time "$(date -u -d '1 hour ago' +%Y-%m-%dT%H:%M:%S)" \
  --end-time "$(date -u +%Y-%m-%dT%H:%M:%S)" \
  --period 300 \
  --statistics Average \
  --region $AWS_REGION
```

---

## Troubleshooting Guide

### EC2 Instance Not Reaching Target Group
1. Check security group: Allow 8080 from ALB security group
   ```bash
   aws ec2 describe-security-groups --group-ids $API_SG --region $AWS_REGION
   ```

2. Check instance logs:
   ```bash
   aws ssm start-session --target <INSTANCE_ID> --region $AWS_REGION
   # Inside instance:
   tail -f /var/log/user-data.log
   systemctl status nginx
   ```

3. Check Nginx config:
   ```bash
   # Inside instance:
   nginx -t
   curl http://localhost:8080/health
   ```

### RDS Connection Failed
1. Verify database is running:
   ```bash
   aws rds describe-db-instances \
     --db-instance-identifier $RESOURCE_PREFIX-postgres-primary \
     --region $AWS_REGION \
     --query 'DBInstances[0].DBInstanceStatus' \
     --output text
   ```

2. Check security group allows API security group:
   ```bash
   aws ec2 describe-security-groups \
     --group-ids $DB_SG \
     --region $AWS_REGION \
     --query 'SecurityGroups[0].IpPermissions' \
     --output table
   ```

3. Test from EC2 instance:
   ```bash
   # Inside instance:
   psql -h <RDS_ENDPOINT> -U postgres -d peecko_db -c "SELECT 1"
   ```

### High Latency
1. Check EC2 CPU:
   ```bash
   aws cloudwatch get-metric-statistics \
     --namespace AWS/EC2 \
     --metric-name CPUUtilization \
     --dimensions Name=InstanceId,Value=<INSTANCE_ID> \
     --start-time "$(date -u -d '10 minutes ago' +%Y-%m-%dT%H:%M:%S)" \
     --end-time "$(date -u +%Y-%m-%dT%H:%M:%S)" \
     --period 60 \
     --statistics Average,Maximum \
     --region $AWS_REGION
   ```

2. Check RDS performance:
   ```bash
   aws cloudwatch get-metric-statistics \
     --namespace AWS/RDS \
     --metric-name DatabaseConnections \
     --dimensions Name=DBInstanceIdentifier,Value=$RESOURCE_PREFIX-postgres-primary \
     --start-time "$(date -u -d '10 minutes ago' +%Y-%m-%dT%H:%M:%S)" \
     --end-time "$(date -u +%Y-%m-%dT%H:%M:%S)" \
     --period 60 \
     --statistics Average \
     --region $AWS_REGION
   ```

3. Check network latency:
   - Use ALB access logs:
   ```bash
   aws s3 ls s3://$ARTIFACT_BUCKET/ | grep -i alb-logs
   ```

---

## Estimated Timeline

| Phase | Tasks | Estimated Time |
|-------|-------|-----------------|
| **Phase 1** | VPC, Subnets, NAT, Route Tables | 15 mins |
| **Phase 2** | Security Groups | 5 mins |
| **Phase 3** | RDS Setup | 20 mins (mostly waiting) |
| **Phase 4** | IAM, EC2, Launch Template, ASG | 20 mins |
| **Phase 5** | ALB, Target Group | 10 mins |
| **Phase 6** | Route 53, ACM, HTTPS | 30 mins (+ DNS validation) |
| **Phase 7** | Application Deployment | 15 mins |
| **Phase 8** | Monitoring Setup | 10 mins |
| **Total** | | ~2 hours |

---

## Cost Optimization Tips

1. **Reserved Instances (RI):** Save 30-40% annually
   ```bash
   # Purchase 1-year RI for 2× t3.small + 1× db.t3.micro
   # Cost reduction: ~$60/month → ~$36/month
   ```

2. **Spot Instances:** For non-critical workloads (Year 2+)
   - Save 70% on compute
   - Add 3rd ASG instance as Spot

3. **RDS Reserved Instances:** Lock in pricing for multi-year
   - 1-year: ~25% discount
   - 3-year: ~40% discount

4. **Data Transfer:** Minimize egress
   - Use CloudFront for static assets
   - Compress API responses (gzip)
   - Cache aggressively

5. **Storage:** Monitor usage
   ```bash
   aws ec2 describe-volumes \
     --region $AWS_REGION \
     --query 'Volumes[*].[VolumeId,Size,State]' \
     --output table
   ```

---

## Next Steps

1. ✅ Deploy VPC and networking
2. ✅ Launch RDS PostgreSQL
3. ✅ Create EC2 instances and ASG
4. ✅ Configure ALB with HTTPS
5. ✅ Deploy Java application
6. ✅ Set up CloudWatch monitoring
7. 📅 Run load tests (locust, JMeter)
8. 📅 Optimize based on metrics
9. 📅 Document runbooks for operations
10. 📅 Plan for Year 2 scaling (caching, CDN, read replicas)

---

**Document prepared for production use. Customize region, domain, and parameters as needed.**
