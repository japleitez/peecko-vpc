#!/bin/bash
#
# AWS Infrastructure Setup Script for prod-peecko
# This script automates the creation of VPC, RDS, EC2, ALB, and related resources
#
# Usage: ./setup-infrastructure.sh
#

set -e  # Exit on error

# Colors for output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
NC='\033[0m' # No Color

# Configuration
RESOURCE_PREFIX="prod-peecko"
AWS_REGION="${AWS_REGION:-eu-west-1}"
AWS_PROFILE="${AWS_PROFILE:-default}"

# State file to save resource IDs
STATE_FILE="/tmp/prod-peecko-state.json"

# Functions
log_info() {
    echo -e "${GREEN}[INFO]${NC} $1"
}

log_warn() {
    echo -e "${YELLOW}[WARN]${NC} $1"
}

log_error() {
    echo -e "${RED}[ERROR]${NC} $1"
}

log_section() {
    echo ""
    echo -e "${GREEN}=== $1 ===${NC}"
    echo ""
}

save_state() {
    local key=$1
    local value=$2
    
    # Create JSON file if it doesn't exist
    if [ ! -f "$STATE_FILE" ]; then
        echo "{}" > "$STATE_FILE"
    fi
    
    # Use jq to update JSON (install jq if not present)
    if command -v jq &> /dev/null; then
        jq ".\"$key\" = \"$value\"" "$STATE_FILE" > "$STATE_FILE.tmp"
        mv "$STATE_FILE.tmp" "$STATE_FILE"
    fi
}

load_state() {
    local key=$1
    if [ -f "$STATE_FILE" ] && command -v jq &> /dev/null; then
        jq -r ".\"$key\" // empty" "$STATE_FILE"
    fi
}

# Verify prerequisites
verify_prerequisites() {
    log_section "Verifying Prerequisites"
    
    if ! command -v aws &> /dev/null; then
        log_error "AWS CLI is not installed. Please install it first."
        exit 1
    fi
    
    log_info "AWS CLI version: $(aws --version)"
    
    # Test AWS credentials
    if ! aws sts get-caller-identity --profile $AWS_PROFILE &> /dev/null; then
        log_error "Cannot authenticate with AWS. Check your credentials."
        exit 1
    fi
    
    ACCOUNT_ID=$(aws sts get-caller-identity --profile $AWS_PROFILE --query Account --output text)
    log_info "AWS Account ID: $ACCOUNT_ID"
    log_info "AWS Region: $AWS_REGION"
}

# Phase 1: Create VPC and Networking
create_vpc_and_networking() {
    log_section "Phase 1: Creating VPC and Networking"
    
    # Check if VPC already exists
    VPC_ID=$(load_state "VPC_ID")
    if [ -n "$VPC_ID" ]; then
        log_info "Using existing VPC: $VPC_ID"
    else
        # Create VPC
        log_info "Creating VPC..."
        VPC_ID=$(aws ec2 create-vpc \
          --cidr-block 10.0.0.0/16 \
          --tag-specifications "ResourceType=vpc,Tags=[{Key=Name,Value=$RESOURCE_PREFIX-vpc}]" \
          --profile $AWS_PROFILE \
          --region $AWS_REGION \
          --query 'Vpc.VpcId' \
          --output text)
        
        save_state "VPC_ID" "$VPC_ID"
        log_info "VPC created: $VPC_ID"
        
        # Enable DNS
        aws ec2 modify-vpc-attribute \
          --vpc-id $VPC_ID \
          --enable-dns-hostnames \
          --profile $AWS_PROFILE \
          --region $AWS_REGION
    fi
    
    # Create Internet Gateway
    log_info "Creating Internet Gateway..."
    IGW_ID=$(aws ec2 create-internet-gateway \
      --tag-specifications "ResourceType=internet-gateway,Tags=[{Key=Name,Value=$RESOURCE_PREFIX-igw}]" \
      --profile $AWS_PROFILE \
      --region $AWS_REGION \
      --query 'InternetGateway.InternetGatewayId' \
      --output text)
    
    save_state "IGW_ID" "$IGW_ID"
    log_info "Internet Gateway created: $IGW_ID"
    
    # Attach IGW to VPC
    aws ec2 attach-internet-gateway \
      --internet-gateway-id $IGW_ID \
      --vpc-id $VPC_ID \
      --profile $AWS_PROFILE \
      --region $AWS_REGION
    
    log_info "Internet Gateway attached to VPC"
    
    # Create Public Subnets
    log_info "Creating Public Subnets..."
    
    PUBLIC_SUBNET_A=$(aws ec2 create-subnet \
      --vpc-id $VPC_ID \
      --cidr-block 10.0.1.0/24 \
      --availability-zone ${AWS_REGION}a \
      --tag-specifications "ResourceType=subnet,Tags=[{Key=Name,Value=$RESOURCE_PREFIX-public-subnet-a}]" \
      --profile $AWS_PROFILE \
      --region $AWS_REGION \
      --query 'Subnet.SubnetId' \
      --output text)
    
    save_state "PUBLIC_SUBNET_A" "$PUBLIC_SUBNET_A"
    
    PUBLIC_SUBNET_B=$(aws ec2 create-subnet \
      --vpc-id $VPC_ID \
      --cidr-block 10.0.2.0/24 \
      --availability-zone ${AWS_REGION}b \
      --tag-specifications "ResourceType=subnet,Tags=[{Key=Name,Value=$RESOURCE_PREFIX-public-subnet-b}]" \
      --profile $AWS_PROFILE \
      --region $AWS_REGION \
      --query 'Subnet.SubnetId' \
      --output text)
    
    save_state "PUBLIC_SUBNET_B" "$PUBLIC_SUBNET_B"
    
    # Enable auto-assign public IP
    aws ec2 modify-subnet-attribute \
      --subnet-id $PUBLIC_SUBNET_A \
      --map-public-ip-on-launch \
      --profile $AWS_PROFILE \
      --region $AWS_REGION
    
    aws ec2 modify-subnet-attribute \
      --subnet-id $PUBLIC_SUBNET_B \
      --map-public-ip-on-launch \
      --profile $AWS_PROFILE \
      --region $AWS_REGION
    
    log_info "Public subnets created: $PUBLIC_SUBNET_A, $PUBLIC_SUBNET_B"
    
    # Create Private Subnets
    log_info "Creating Private Subnets..."
    
    PRIVATE_SUBNET_A=$(aws ec2 create-subnet \
      --vpc-id $VPC_ID \
      --cidr-block 10.0.10.0/24 \
      --availability-zone ${AWS_REGION}a \
      --tag-specifications "ResourceType=subnet,Tags=[{Key=Name,Value=$RESOURCE_PREFIX-private-subnet-a}]" \
      --profile $AWS_PROFILE \
      --region $AWS_REGION \
      --query 'Subnet.SubnetId' \
      --output text)
    
    save_state "PRIVATE_SUBNET_A" "$PRIVATE_SUBNET_A"
    
    PRIVATE_SUBNET_B=$(aws ec2 create-subnet \
      --vpc-id $VPC_ID \
      --cidr-block 10.0.11.0/24 \
      --availability-zone ${AWS_REGION}b \
      --tag-specifications "ResourceType=subnet,Tags=[{Key=Name,Value=$RESOURCE_PREFIX-private-subnet-b}]" \
      --profile $AWS_PROFILE \
      --region $AWS_REGION \
      --query 'Subnet.SubnetId' \
      --output text)
    
    save_state "PRIVATE_SUBNET_B" "$PRIVATE_SUBNET_B"
    
    log_info "Private subnets created: $PRIVATE_SUBNET_A, $PRIVATE_SUBNET_B"
    
    # Create Database Subnets
    log_info "Creating Database Subnets..."
    
    DB_SUBNET_A=$(aws ec2 create-subnet \
      --vpc-id $VPC_ID \
      --cidr-block 10.0.20.0/24 \
      --availability-zone ${AWS_REGION}a \
      --tag-specifications "ResourceType=subnet,Tags=[{Key=Name,Value=$RESOURCE_PREFIX-db-subnet-a}]" \
      --profile $AWS_PROFILE \
      --region $AWS_REGION \
      --query 'Subnet.SubnetId' \
      --output text)
    
    save_state "DB_SUBNET_A" "$DB_SUBNET_A"
    
    DB_SUBNET_B=$(aws ec2 create-subnet \
      --vpc-id $VPC_ID \
      --cidr-block 10.0.21.0/24 \
      --availability-zone ${AWS_REGION}b \
      --tag-specifications "ResourceType=subnet,Tags=[{Key=Name,Value=$RESOURCE_PREFIX-db-subnet-b}]" \
      --profile $AWS_PROFILE \
      --region $AWS_REGION \
      --query 'Subnet.SubnetId' \
      --output text)
    
    save_state "DB_SUBNET_B" "$DB_SUBNET_B"
    
    log_info "Database subnets created: $DB_SUBNET_A, $DB_SUBNET_B"
}

# Phase 2: Create Route Tables and NAT Gateways
create_routing() {
    log_section "Phase 2: Creating Route Tables and NAT Gateways"
    
    VPC_ID=$(load_state "VPC_ID")
    IGW_ID=$(load_state "IGW_ID")
    PUBLIC_SUBNET_A=$(load_state "PUBLIC_SUBNET_A")
    PUBLIC_SUBNET_B=$(load_state "PUBLIC_SUBNET_B")
    PRIVATE_SUBNET_A=$(load_state "PRIVATE_SUBNET_A")
    PRIVATE_SUBNET_B=$(load_state "PRIVATE_SUBNET_B")
    DB_SUBNET_A=$(load_state "DB_SUBNET_A")
    DB_SUBNET_B=$(load_state "DB_SUBNET_B")
    
    # Create Public Route Table
    log_info "Creating public route table..."
    PUBLIC_ROUTE_TABLE=$(aws ec2 create-route-table \
      --vpc-id $VPC_ID \
      --tag-specifications "ResourceType=route-table,Tags=[{Key=Name,Value=$RESOURCE_PREFIX-public-rt}]" \
      --profile $AWS_PROFILE \
      --region $AWS_REGION \
      --query 'RouteTable.RouteTableId' \
      --output text)
    
    save_state "PUBLIC_ROUTE_TABLE" "$PUBLIC_ROUTE_TABLE"
    
    # Add route to IGW
    aws ec2 create-route \
      --route-table-id $PUBLIC_ROUTE_TABLE \
      --destination-cidr-block 0.0.0.0/0 \
      --gateway-id $IGW_ID \
      --profile $AWS_PROFILE \
      --region $AWS_REGION
    
    # Associate public subnets
    aws ec2 associate-route-table \
      --subnet-id $PUBLIC_SUBNET_A \
      --route-table-id $PUBLIC_ROUTE_TABLE \
      --profile $AWS_PROFILE \
      --region $AWS_REGION
    
    aws ec2 associate-route-table \
      --subnet-id $PUBLIC_SUBNET_B \
      --route-table-id $PUBLIC_ROUTE_TABLE \
      --profile $AWS_PROFILE \
      --region $AWS_REGION
    
    log_info "Public route table configured"
    
    # Create Elastic IPs for NAT Gateways
    log_info "Creating Elastic IPs and NAT Gateways..."
    
    EIP_A=$(aws ec2 allocate-address \
      --domain vpc \
      --tag-specifications "ResourceType=elastic-ip,Tags=[{Key=Name,Value=$RESOURCE_PREFIX-eip-nat-a}]" \
      --profile $AWS_PROFILE \
      --region $AWS_REGION \
      --query 'AllocationId' \
      --output text)
    
    save_state "EIP_A" "$EIP_A"
    
    NAT_A=$(aws ec2 create-nat-gateway \
      --subnet-id $PUBLIC_SUBNET_A \
      --allocation-id $EIP_A \
      --tag-specifications "ResourceType=natgateway,Tags=[{Key=Name,Value=$RESOURCE_PREFIX-nat-a}]" \
      --profile $AWS_PROFILE \
      --region $AWS_REGION \
      --query 'NatGateway.NatGatewayId' \
      --output text)
    
    save_state "NAT_A" "$NAT_A"
    
    log_info "Waiting for NAT Gateway A to be available (this takes ~2 minutes)..."
    aws ec2 wait nat-gateway-available \
      --nat-gateway-ids $NAT_A \
      --profile $AWS_PROFILE \
      --region $AWS_REGION
    
    log_info "NAT Gateway A is available"
    
    EIP_B=$(aws ec2 allocate-address \
      --domain vpc \
      --tag-specifications "ResourceType=elastic-ip,Tags=[{Key=Name,Value=$RESOURCE_PREFIX-eip-nat-b}]" \
      --profile $AWS_PROFILE \
      --region $AWS_REGION \
      --query 'AllocationId' \
      --output text)
    
    save_state "EIP_B" "$EIP_B"
    
    NAT_B=$(aws ec2 create-nat-gateway \
      --subnet-id $PUBLIC_SUBNET_B \
      --allocation-id $EIP_B \
      --tag-specifications "ResourceType=natgateway,Tags=[{Key=Name,Value=$RESOURCE_PREFIX-nat-b}]" \
      --profile $AWS_PROFILE \
      --region $AWS_REGION \
      --query 'NatGateway.NatGatewayId' \
      --output text)
    
    save_state "NAT_B" "$NAT_B"
    
    log_info "Waiting for NAT Gateway B to be available..."
    aws ec2 wait nat-gateway-available \
      --nat-gateway-ids $NAT_B \
      --profile $AWS_PROFILE \
      --region $AWS_REGION
    
    log_info "NAT Gateway B is available"
    
    # Create Private Route Tables
    log_info "Creating private route tables..."
    
    PRIVATE_ROUTE_TABLE_A=$(aws ec2 create-route-table \
      --vpc-id $VPC_ID \
      --tag-specifications "ResourceType=route-table,Tags=[{Key=Name,Value=$RESOURCE_PREFIX-private-rt-a}]" \
      --profile $AWS_PROFILE \
      --region $AWS_REGION \
      --query 'RouteTable.RouteTableId' \
      --output text)
    
    save_state "PRIVATE_ROUTE_TABLE_A" "$PRIVATE_ROUTE_TABLE_A"
    
    PRIVATE_ROUTE_TABLE_B=$(aws ec2 create-route-table \
      --vpc-id $VPC_ID \
      --tag-specifications "ResourceType=route-table,Tags=[{Key=Name,Value=$RESOURCE_PREFIX-private-rt-b}]" \
      --profile $AWS_PROFILE \
      --region $AWS_REGION \
      --query 'RouteTable.RouteTableId' \
      --output text)
    
    save_state "PRIVATE_ROUTE_TABLE_B" "$PRIVATE_ROUTE_TABLE_B"
    
    # Add routes to NAT Gateways
    aws ec2 create-route \
      --route-table-id $PRIVATE_ROUTE_TABLE_A \
      --destination-cidr-block 0.0.0.0/0 \
      --nat-gateway-id $NAT_A \
      --profile $AWS_PROFILE \
      --region $AWS_REGION
    
    aws ec2 create-route \
      --route-table-id $PRIVATE_ROUTE_TABLE_B \
      --destination-cidr-block 0.0.0.0/0 \
      --nat-gateway-id $NAT_B \
      --profile $AWS_PROFILE \
      --region $AWS_REGION
    
    # Associate private subnets
    aws ec2 associate-route-table \
      --subnet-id $PRIVATE_SUBNET_A \
      --route-table-id $PRIVATE_ROUTE_TABLE_A \
      --profile $AWS_PROFILE \
      --region $AWS_REGION
    
    aws ec2 associate-route-table \
      --subnet-id $PRIVATE_SUBNET_B \
      --route-table-id $PRIVATE_ROUTE_TABLE_B \
      --profile $AWS_PROFILE \
      --region $AWS_REGION
    
    # Associate DB subnets
    aws ec2 associate-route-table \
      --subnet-id $DB_SUBNET_A \
      --route-table-id $PRIVATE_ROUTE_TABLE_A \
      --profile $AWS_PROFILE \
      --region $AWS_REGION
    
    aws ec2 associate-route-table \
      --subnet-id $DB_SUBNET_B \
      --route-table-id $PRIVATE_ROUTE_TABLE_B \
      --profile $AWS_PROFILE \
      --region $AWS_REGION
    
    log_info "Route tables and NAT Gateways configured"
}

# Phase 3: Create Security Groups
create_security_groups() {
    log_section "Phase 3: Creating Security Groups"
    
    VPC_ID=$(load_state "VPC_ID")
    
    # ALB Security Group
    log_info "Creating ALB Security Group..."
    ALB_SG=$(aws ec2 create-security-group \
      --group-name $RESOURCE_PREFIX-alb-sg \
      --description "ALB security group - HTTP/HTTPS from internet" \
      --vpc-id $VPC_ID \
      --tag-specifications "ResourceType=security-group,Tags=[{Key=Name,Value=$RESOURCE_PREFIX-alb-sg}]" \
      --profile $AWS_PROFILE \
      --region $AWS_REGION \
      --query 'GroupId' \
      --output text)
    
    save_state "ALB_SG" "$ALB_SG"
    
    aws ec2 authorize-security-group-ingress \
      --group-id $ALB_SG \
      --protocol tcp \
      --port 80 \
      --cidr 0.0.0.0/0 \
      --profile $AWS_PROFILE \
      --region $AWS_REGION
    
    aws ec2 authorize-security-group-ingress \
      --group-id $ALB_SG \
      --protocol tcp \
      --port 443 \
      --cidr 0.0.0.0/0 \
      --profile $AWS_PROFILE \
      --region $AWS_REGION
    
    log_info "ALB Security Group created: $ALB_SG"
    
    # API Security Group
    log_info "Creating API Security Group..."
    API_SG=$(aws ec2 create-security-group \
      --group-name $RESOURCE_PREFIX-api-sg \
      --description "API servers - only from ALB" \
      --vpc-id $VPC_ID \
      --tag-specifications "ResourceType=security-group,Tags=[{Key=Name,Value=$RESOURCE_PREFIX-api-sg}]" \
      --profile $AWS_PROFILE \
      --region $AWS_REGION \
      --query 'GroupId' \
      --output text)
    
    save_state "API_SG" "$API_SG"
    
    aws ec2 authorize-security-group-ingress \
      --group-id $API_SG \
      --protocol tcp \
      --port 8080 \
      --source-group $ALB_SG \
      --profile $AWS_PROFILE \
      --region $AWS_REGION
    
    aws ec2 authorize-security-group-ingress \
      --group-id $API_SG \
      --protocol tcp \
      --port 22 \
      --cidr 0.0.0.0/0 \
      --profile $AWS_PROFILE \
      --region $AWS_REGION
    
    log_info "API Security Group created: $API_SG"
    
    # Database Security Group
    log_info "Creating Database Security Group..."
    DB_SG=$(aws ec2 create-security-group \
      --group-name $RESOURCE_PREFIX-db-sg \
      --description "RDS PostgreSQL - only from API servers" \
      --vpc-id $VPC_ID \
      --tag-specifications "ResourceType=security-group,Tags=[{Key=Name,Value=$RESOURCE_PREFIX-db-sg}]" \
      --profile $AWS_PROFILE \
      --region $AWS_REGION \
      --query 'GroupId' \
      --output text)
    
    save_state "DB_SG" "$DB_SG"
    
    aws ec2 authorize-security-group-ingress \
      --group-id $DB_SG \
      --protocol tcp \
      --port 5432 \
      --source-group $API_SG \
      --profile $AWS_PROFILE \
      --region $AWS_REGION
    
    log_info "Database Security Group created: $DB_SG"
}

# Show summary
show_summary() {
    log_section "Infrastructure Setup Complete"
    
    VPC_ID=$(load_state "VPC_ID")
    PUBLIC_SUBNET_A=$(load_state "PUBLIC_SUBNET_A")
    PUBLIC_SUBNET_B=$(load_state "PUBLIC_SUBNET_B")
    PRIVATE_SUBNET_A=$(load_state "PRIVATE_SUBNET_A")
    PRIVATE_SUBNET_B=$(load_state "PRIVATE_SUBNET_B")
    DB_SUBNET_A=$(load_state "DB_SUBNET_A")
    DB_SUBNET_B=$(load_state "DB_SUBNET_B")
    
    echo "VPC Setup:"
    echo "  VPC ID: $VPC_ID"
    echo "  Public Subnets: $PUBLIC_SUBNET_A, $PUBLIC_SUBNET_B"
    echo "  Private Subnets: $PRIVATE_SUBNET_A, $PRIVATE_SUBNET_B"
    echo "  Database Subnets: $DB_SUBNET_A, $DB_SUBNET_B"
    echo ""
    echo "State file saved to: $STATE_FILE"
    echo ""
    log_info "Next steps:"
    echo "  1. Run the Phase 3+ setup steps from the main documentation"
    echo "  2. Create RDS PostgreSQL database"
    echo "  3. Launch EC2 instances with ALB"
    echo "  4. Deploy your Java application"
}

# Main execution
main() {
    log_section "AWS Infrastructure Setup - prod-peecko"
    
    verify_prerequisites
    create_vpc_and_networking
    create_routing
    create_security_groups
    show_summary
}

# Run main function
main "$@"
