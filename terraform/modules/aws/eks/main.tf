# -----------------------------------------------------------------------------
# IAM Roles para EKS (Apenas criadas se não estiver usando a LabRole do Academy)
# -----------------------------------------------------------------------------
locals {
  use_lab_role = var.lab_role_arn != ""
  ami_type     = var.node_architecture == "arm64" ? "AL2023_ARM_64_STANDARD" : "AL2023_x86_64_STANDARD"

  allowed_instance_families = var.node_architecture == "arm64" ? [
    "t4g.*",
    "c6g.*",
    "c7g.*",
    "m6g.*",
    "m7g.*"
    ] : [
    "t3.*",
    "t3a.*",
    "t8i.*",
    "c5.*",
    "c5a.*",
    "c6i.*",
    "c6a.*",
    "c7i.*",
    "c7i-flex.*",
    "c7a.*",
    "m5.*",
    "m5a.*",
    "m6i.*",
    "m6a.*",
    "m7i.*",
    "m7i-flex.*"
  ]

  selected_instance_types = length(var.instance_types) > 0 ? var.instance_types : sort(setintersection(
    data.aws_ec2_instance_types.spot_candidates.instance_types,
    data.aws_ec2_instance_type_offerings.available.instance_types
  ))
}

# Descoberta dinâmica de tipos de instância Spot por especificação de hardware (vCPU, RAM e Arquitetura)
data "aws_ec2_instance_types" "spot_candidates" {
  filter {
    name   = "vcpu-info.default-vcpus"
    values = [for v in var.node_vcpus : tostring(v)]
  }

  filter {
    name   = "memory-info.size-in-mib"
    values = [for m in var.node_memory_gib : tostring(m * 1024)]
  }

  filter {
    name   = "processor-info.supported-architecture"
    values = [var.node_architecture]
  }

  filter {
    name   = "supported-usage-class"
    values = ["spot"]
  }

  filter {
    name   = "current-generation"
    values = ["true"]
  }

  filter {
    name   = "bare-metal"
    values = ["false"]
  }

  filter {
    name   = "instance-storage-supported"
    values = ["false"]
  }

  filter {
    name   = "instance-type"
    values = local.allowed_instance_families
  }

  dynamic "filter" {
    for_each = var.free_tier_only ? [1] : []
    content {
      name   = "free-tier-eligible"
      values = ["true"]
    }
  }
}

data "aws_ec2_instance_type_offerings" "available" {
  location_type = "region"
}

# Cluster IAM Role
resource "aws_iam_role" "cluster" {
  count = local.use_lab_role ? 0 : 1
  name  = "${var.cluster_name}-cluster-role"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Action = "sts:AssumeRole"
      Effect = "Allow"
      Principal = {
        Service = "eks.amazonaws.com"
      }
    }]
  })

  tags = {
    Name        = "${var.cluster_name}-cluster-role"
    Environment = var.environment
    Project     = var.project_name
  }
}

resource "aws_iam_role_policy_attachment" "cluster_policy" {
  count      = local.use_lab_role ? 0 : 1
  policy_arn = "arn:aws:iam::aws:policy/AmazonEKSClusterPolicy"
  role       = aws_iam_role.cluster[0].name
}

# Node Group IAM Role
resource "aws_iam_role" "node" {
  count = local.use_lab_role ? 0 : 1
  name  = "${var.cluster_name}-node-role"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Action = "sts:AssumeRole"
      Effect = "Allow"
      Principal = {
        Service = "ec2.amazonaws.com"
      }
    }]
  })

  tags = {
    Name        = "${var.cluster_name}-node-role"
    Environment = var.environment
    Project     = var.project_name
  }
}

resource "aws_iam_role_policy_attachment" "node_worker" {
  count      = local.use_lab_role ? 0 : 1
  policy_arn = "arn:aws:iam::aws:policy/AmazonEKSWorkerNodePolicy"
  role       = aws_iam_role.node[0].name
}

resource "aws_iam_role_policy_attachment" "node_cni" {
  count      = local.use_lab_role ? 0 : 1
  policy_arn = "arn:aws:iam::aws:policy/AmazonEKS_CNI_Policy"
  role       = aws_iam_role.node[0].name
}

resource "aws_iam_role_policy_attachment" "node_registry" {
  count      = local.use_lab_role ? 0 : 1
  policy_arn = "arn:aws:iam::aws:policy/AmazonEC2ContainerRegistryReadOnly"
  role       = aws_iam_role.node[0].name
}

resource "aws_iam_role_policy_attachment" "node_sqs" {
  count      = local.use_lab_role ? 0 : 1
  policy_arn = "arn:aws:iam::aws:policy/AmazonSQSFullAccess"
  role       = aws_iam_role.node[0].name
}

resource "aws_iam_role_policy_attachment" "node_dynamodb" {
  count      = local.use_lab_role ? 0 : 1
  policy_arn = "arn:aws:iam::aws:policy/AmazonDynamoDBFullAccess"
  role       = aws_iam_role.node[0].name
}

resource "aws_iam_role_policy_attachment" "node_secretsmanager" {
  count      = local.use_lab_role ? 0 : 1
  policy_arn = "arn:aws:iam::aws:policy/SecretsManagerReadWrite"
  role       = aws_iam_role.node[0].name
}

# -----------------------------------------------------------------------------
# EKS Cluster
# -----------------------------------------------------------------------------
resource "aws_eks_cluster" "main" {
  name     = var.cluster_name
  role_arn = local.use_lab_role ? var.lab_role_arn : aws_iam_role.cluster[0].arn
  version  = var.cluster_version != "" ? var.cluster_version : null

  vpc_config {
    subnet_ids              = var.subnet_ids
    endpoint_private_access = true
    endpoint_public_access  = true
    public_access_cidrs     = var.public_access_cidrs
  }

  access_config {
    authentication_mode                         = "API_AND_CONFIG_MAP"
    bootstrap_cluster_creator_admin_permissions = true
  }

  upgrade_policy {
    support_type = "STANDARD"
  }

  depends_on = [
    aws_iam_role_policy_attachment.cluster_policy
  ]

  tags = {
    Name        = var.cluster_name
    Environment = var.environment
    Project     = var.project_name
  }
}

# -----------------------------------------------------------------------------
# Acesso de administrador ao cluster (console AWS como root/usuário/role)
# -----------------------------------------------------------------------------
data "aws_caller_identity" "current" {}

locals {
  admin_principal_arns = length(var.admin_principal_arns) > 0 ? var.admin_principal_arns : ["arn:aws:iam::${data.aws_caller_identity.current.account_id}:root"]
}

resource "aws_eks_access_entry" "admin" {
  for_each      = toset(local.admin_principal_arns)
  cluster_name  = aws_eks_cluster.main.name
  principal_arn = each.value
  type          = "STANDARD"
}

resource "aws_eks_access_policy_association" "admin" {
  for_each      = toset(local.admin_principal_arns)
  cluster_name  = aws_eks_cluster.main.name
  principal_arn = each.value
  policy_arn    = "arn:aws:eks::aws:cluster-access-policy/AmazonEKSClusterAdminPolicy"

  access_scope {
    type = "cluster"
  }

  depends_on = [aws_eks_access_entry.admin]
}

# -----------------------------------------------------------------------------
# Launch Template para IMDSv2 Hop Limit = 2 (permite Pods usarem IAM Role no AL2023)
# -----------------------------------------------------------------------------
resource "aws_launch_template" "node" {
  name_prefix = "${var.project_name}-eks-node-"

  metadata_options {
    http_endpoint               = "enabled"
    http_tokens                 = "required"
    http_put_response_hop_limit = 2
  }

  tag_specifications {
    resource_type = "instance"
    tags = {
      Name        = "${var.project_name}-eks-worker"
      Environment = var.environment
      Project     = var.project_name
    }
  }
}

# -----------------------------------------------------------------------------
# EKS Managed Node Group
# -----------------------------------------------------------------------------
resource "aws_eks_node_group" "main" {
  cluster_name    = aws_eks_cluster.main.name
  node_group_name = "${var.project_name}-nodes"
  node_role_arn   = local.use_lab_role ? var.lab_role_arn : aws_iam_role.node[0].arn
  subnet_ids      = var.node_subnet_ids
  ami_type        = local.ami_type
  capacity_type   = var.capacity_type
  instance_types  = local.selected_instance_types

  launch_template {
    id      = aws_launch_template.node.id
    version = aws_launch_template.node.latest_version
  }

  scaling_config {
    desired_size = var.desired_size
    min_size     = var.min_size
    max_size     = var.max_size
  }

  update_config {
    max_unavailable = 1
  }

  depends_on = [
    aws_iam_role_policy_attachment.node_worker,
    aws_iam_role_policy_attachment.node_cni,
    aws_iam_role_policy_attachment.node_registry,
  ]

  tags = {
    Name                                        = "${var.project_name}-nodes"
    Environment                                 = var.environment
    Project                                     = var.project_name
    "kubernetes.io/cluster/${var.cluster_name}" = "owned"
  }
}
