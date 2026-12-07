# Descobre automaticamente a versão minor padrão ativa do PostgreSQL 15 na região
data "aws_rds_engine_version" "postgres" {
  engine       = "postgres"
  version      = var.postgres_version
  default_only = true
}

# DB Subnet Group compartilhado entre as 3 instâncias RDS (requer pelo menos 2 AZs)
resource "aws_db_subnet_group" "main" {
  name        = "${var.project_name}-${var.environment}-db-subnet-group"
  subnet_ids  = var.private_subnet_ids
  description = "DB subnet group for ToggleMaster 3x RDS PostgreSQL"

  tags = {
    Name        = "${var.project_name}-${var.environment}-db-subnet-group"
    Environment = var.environment
    Project     = var.project_name
  }
}

# Gerador de senha forte para os bancos de dados caso não seja fornecida
resource "random_password" "master_password" {
  length           = 16
  special          = false
}

locals {
  password = var.db_password != "" ? var.db_password : random_password.master_password.result
}

# 1. RDS PostgreSQL - auth-service (auth_db)
resource "aws_db_instance" "auth" {
  identifier              = "${var.project_name}-${var.environment}-auth-db"
  engine                  = "postgres"
  engine_version          = data.aws_rds_engine_version.postgres.version
  instance_class          = var.db_instance_class
  storage_type            = "gp2"
  allocated_storage       = var.db_allocated_storage
  max_allocated_storage   = 0
  backup_retention_period = 0
  multi_az                = false
  db_name                 = "auth_db"
  username                = var.db_user
  password                = local.password
  db_subnet_group_name    = aws_db_subnet_group.main.name
  vpc_security_group_ids  = [var.rds_sg_id]

  publicly_accessible = false
  skip_final_snapshot = true

  tags = {
    Name        = "${var.project_name}-${var.environment}-auth-db"
    Service     = "auth-service"
    Environment = var.environment
    Project     = var.project_name
  }
}

# 2. RDS PostgreSQL - flag-service (flags_db)
resource "aws_db_instance" "flags" {
  identifier              = "${var.project_name}-${var.environment}-flags-db"
  engine                  = "postgres"
  engine_version          = data.aws_rds_engine_version.postgres.version
  instance_class          = var.db_instance_class
  storage_type            = "gp2"
  allocated_storage       = var.db_allocated_storage
  max_allocated_storage   = 0
  backup_retention_period = 0
  multi_az                = false
  db_name                 = "flags_db"
  username                = var.db_user
  password                = local.password
  db_subnet_group_name    = aws_db_subnet_group.main.name
  vpc_security_group_ids  = [var.rds_sg_id]

  publicly_accessible = false
  skip_final_snapshot = true

  tags = {
    Name        = "${var.project_name}-${var.environment}-flags-db"
    Service     = "flag-service"
    Environment = var.environment
    Project     = var.project_name
  }
}

# 3. RDS PostgreSQL - targeting-service (targeting_db)
resource "aws_db_instance" "targeting" {
  identifier              = "${var.project_name}-${var.environment}-targeting-db"
  engine                  = "postgres"
  engine_version          = data.aws_rds_engine_version.postgres.version
  instance_class          = var.db_instance_class
  storage_type            = "gp2"
  allocated_storage       = var.db_allocated_storage
  max_allocated_storage   = 0
  backup_retention_period = 0
  multi_az                = false
  db_name                 = "targeting_db"
  username                = var.db_user
  password                = local.password
  db_subnet_group_name    = aws_db_subnet_group.main.name
  vpc_security_group_ids  = [var.rds_sg_id]

  publicly_accessible = false
  skip_final_snapshot = true

  tags = {
    Name        = "${var.project_name}-${var.environment}-targeting-db"
    Service     = "targeting-service"
    Environment = var.environment
    Project     = var.project_name
  }
}
