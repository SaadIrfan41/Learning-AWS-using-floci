# The network: a VPC with 4 subnets in 2 Availability Zones.
#   public-a, public-b : the load balancer and the two EC2 servers (they have an internet route)
#   db-a, db-b         : the database (no internet route at all)

locals {
  subnets = {
    "public-a" = { cidr = "10.0.1.0/24", az = "${var.region}a", public = true }
    "public-b" = { cidr = "10.0.2.0/24", az = "${var.region}b", public = true }
    "db-a"     = { cidr = "10.0.21.0/24", az = "${var.region}a", public = false }
    "db-b"     = { cidr = "10.0.22.0/24", az = "${var.region}b", public = false }
  }

  public_subnet_ids = [for key, subnet in aws_subnet.this : subnet.id if local.subnets[key].public]
  db_subnet_ids     = [for key, subnet in aws_subnet.this : subnet.id if !local.subnets[key].public]
}

resource "aws_vpc" "main" {
  cidr_block           = "10.0.0.0/16"
  enable_dns_support   = true
  enable_dns_hostnames = true # RDS gives the database a DNS name; this lets the VPC resolve it

  tags = { Name = "${var.name}-vpc" }
}

resource "aws_subnet" "this" {
  for_each = local.subnets

  vpc_id                  = aws_vpc.main.id
  cidr_block              = each.value.cidr
  availability_zone       = each.value.az
  map_public_ip_on_launch = each.value.public

  tags = { Name = "${var.name}-${each.key}" }
}

# The VPC's door to the internet.
resource "aws_internet_gateway" "main" {
  vpc_id = aws_vpc.main.id
  tags   = { Name = "${var.name}-igw" }
}

# Public subnets send all non-local traffic to the internet gateway.
# The db subnets keep the VPC's main route table, which only knows the VPC itself.
resource "aws_route_table" "public" {
  vpc_id = aws_vpc.main.id

  route {
    cidr_block = "0.0.0.0/0"
    gateway_id = aws_internet_gateway.main.id
  }

  tags = { Name = "${var.name}-public" }
}

resource "aws_route_table_association" "public" {
  for_each = { for key, value in local.subnets : key => value if value.public }

  subnet_id      = aws_subnet.this[each.key].id
  route_table_id = aws_route_table.public.id
}
