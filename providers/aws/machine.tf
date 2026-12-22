# A stock EC2 default security group has no inbound rules, so nothing could SSH in. This makes
# one named codex-remote-ssh in the default VPC. Canonical's images log in as `ubuntu`.

data "aws_vpc" "default" {
  default = true
}

data "aws_ami" "image" {
  count       = var.image == "" ? 1 : 0
  most_recent = true
  owners      = ["099720109477"] # Canonical
  filter {
    name   = "name"
    values = ["ubuntu/images/hvm-ssd*/ubuntu-*-26.04-amd64-server-*"]
  }
}

resource "aws_key_pair" "machine" {
  key_name   = "codex-remote-${var.name}"
  public_key = trimspace(var.ssh_public_key)
  tags       = var.tags
}

# Shared across machines, hence the fixed name and the lifecycle guard.
resource "aws_security_group" "ssh" {
  name        = "codex-remote-ssh"
  # ASCII only: EC2 rejects a GroupDescription with anything outside it.
  description = "Codex Remote - inbound SSH for managed Codex machines"
  vpc_id      = data.aws_vpc.default.id

  ingress {
    description = "SSH"
    from_port   = 22
    to_port     = 22
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }

  egress {
    from_port        = 0
    to_port          = 0
    protocol         = "-1"
    cidr_blocks      = ["0.0.0.0/0"]
    ipv6_cidr_blocks = ["::/0"]
  }

  lifecycle {
    create_before_destroy = true
  }
}

resource "aws_instance" "machine" {
  ami                    = var.image == "" ? data.aws_ami.image[0].id : var.image
  instance_type          = var.size
  key_name               = aws_key_pair.machine.key_name
  vpc_security_group_ids = [aws_security_group.ssh.id]
  user_data              = var.user_data

  root_block_device {
    volume_size = 40
    volume_type = "gp3"
  }

  tags = merge(var.tags, { Name = var.name })

  lifecycle {
    ignore_changes = [ami, user_data]
  }
}

output "instance_id"   { value = aws_instance.machine.id }
output "instance_name" { value = var.name }
output "public_ipv4"   { value = aws_instance.machine.public_ip }
output "public_ipv6"   { value = "" }
output "private_ipv4"  { value = aws_instance.machine.private_ip }
output "state"         { value = aws_instance.machine.instance_state }
output "region"        { value = var.region }
output "size"          { value = aws_instance.machine.instance_type }
output "image"         { value = aws_instance.machine.ami }
