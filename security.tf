# --- WEB TIER SECURITY GROUP ---
resource "aws_security_group" "web_sg" {
  name        = "web-sg"
  description = "Allow HTTP and SSH inbound"
  vpc_id      = aws_vpc.main.id

  # 1. Allow HTTP (Website traffic)
  ingress {
    from_port   = 80
    to_port     = 80
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }

  # 2. Allow SSH (Management traffic) <-- NEW
  ingress {
    from_port   = 22
    to_port     = 22
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"] # In production, restrict this to your specific IP!
  }

  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }
}

# --- APP TIER SECURITY GROUP ---
resource "aws_security_group" "app_sg" {
  name        = "app-sg"
  description = "Allow traffic from Web Tier"
  vpc_id      = aws_vpc.main.id

  # 1. Allow Flask traffic (Application Logic)
  ingress {
    from_port       = 5000
    to_port         = 5000
    protocol        = "tcp"
    security_groups = [aws_security_group.web_sg.id]
  }

  # 2. Allow SSH from Web Tier (Bastion Host Logic) <-- NEW
  ingress {
    from_port       = 22
    to_port         = 22
    protocol        = "tcp"
    security_groups = [aws_security_group.web_sg.id]
  }

  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }
}

# --- DB TIER SECURITY GROUP ---
resource "aws_security_group" "db_sg" {
  name        = "db-sg"
  description = "Allow traffic from App Tier"
  vpc_id      = aws_vpc.main.id

  ingress {
    from_port       = 3306
    to_port         = 3306
    protocol        = "tcp"
    security_groups = [aws_security_group.app_sg.id]
  }
  
  # DB usually doesn't need SSH access, so we leave it closed.
}
