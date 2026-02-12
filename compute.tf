# --- 1. DEFINE THE KEY PAIR ---
# Ensure you have run 'ssh-keygen -f my-key' in your terminal first!
resource "aws_key_pair" "deployer" {
  key_name   = "deployer-key"
  public_key = file("${path.module}/my-key.pub")
}

# --- 2. DYNAMIC AMI LOOKUP ---
data "aws_ami" "ubuntu" {
  most_recent = true
  owners      = ["099720109477"] # Canonical

  filter {
    name   = "name"
    values = ["ubuntu/images/hvm-ssd/ubuntu-jammy-22.04-amd64-server-*"]
  }
  filter {
    name   = "virtualization-type"
    values = ["hvm"]
  }
}

# --- 3. APP TIER ---
resource "aws_instance" "app_server" {
  ami                    = data.aws_ami.ubuntu.id
  instance_type          = "t3.micro"
  
  # CRITICAL: This allows you to SSH in. 
  # If this line is missing, you are locked out.
  key_name               = aws_key_pair.deployer.key_name 
  
  subnet_id              = aws_subnet.private_app.id
  vpc_security_group_ids = [aws_security_group.app_sg.id]

  user_data = <<-EOF
              #!/bin/bash
              # Redirect logs for debugging
              exec > >(tee /var/log/user-data.log|logger -t user-data -s 2>/dev/console) 2>&1
              
              echo "Starting Setup..."

              # Wait for apt lock
              while fuser /var/lib/dpkg/lock >/dev/null 2>&1 ; do
                  sleep 5
              done

              # Install Dependencies
              apt-get update -y
              apt-get install -y python3-pip python3-dev default-libmysqlclient-dev build-essential pkg-config

              # Install Python Packages
              # FIX: Removed '--break-system-packages' as it is not supported in Ubuntu 22.04
              pip3 install flask mysqlclient

              # Setup App
              mkdir -p /home/ubuntu/app
              
              cat <<EOT > /home/ubuntu/app/app.py
              from flask import Flask
              import MySQLdb

              app = Flask(__name__)

              @app.route("/")
              def hello():
                  try:
                      db = MySQLdb.connect(
                          host="${aws_db_instance.default.address}",
                          user="${aws_db_instance.default.username}",
                          passwd="${aws_db_instance.default.password}",
                          db="${aws_db_instance.default.db_name}"
                      )
                      cur = db.cursor()
                      cur.execute("CREATE TABLE IF NOT EXISTS hits (id INT AUTO_INCREMENT PRIMARY KEY, message VARCHAR(255))")
                      cur.execute("INSERT INTO hits (message) VALUES ('Hello from App Tier!')")
                      db.commit()
                      cur.execute("SELECT COUNT(*) FROM hits")
                      count = cur.fetchone()[0]
                      db.close()
                      return f"Success! DB Hits: {count}"
                  except Exception as e:
                      return f"Error: {str(e)}"

              if __name__ == "__main__":
                  app.run(host="0.0.0.0", port=5000)
              EOT

              # Systemd Service
              cat <<EOT > /etc/systemd/system/flaskapp.service
              [Unit]
              Description=Flask App
              After=network.target

              [Service]
              User=ubuntu
              WorkingDirectory=/home/ubuntu/app
              ExecStart=/usr/bin/python3 /home/ubuntu/app/app.py
              Restart=always

              [Install]
              WantedBy=multi-user.target
              EOT

              systemctl daemon-reload
              systemctl enable flaskapp
              systemctl start flaskapp
              EOF

  tags = { Name = "App-Server" }
  depends_on = [aws_db_instance.default]
}

# --- 4. WEB TIER ---
resource "aws_instance" "web_server" {
  ami                    = data.aws_ami.ubuntu.id
  instance_type          = "t3.micro"
  key_name               = aws_key_pair.deployer.key_name
  subnet_id              = aws_subnet.public_web.id
  vpc_security_group_ids = [aws_security_group.web_sg.id]

  user_data = <<-EOF
              #!/bin/bash
              apt-get update -y
              apt-get install -y nginx
              rm /etc/nginx/sites-enabled/default

              cat <<EOT > /etc/nginx/conf.d/app.conf
              server {
                  listen 80;
                  location / {
                      proxy_pass http://${aws_instance.app_server.private_ip}:5000;
                  }
              }
              EOT
              
              systemctl restart nginx
              EOF

  tags = { Name = "Web-Server" }
  depends_on = [aws_instance.app_server] 
}
