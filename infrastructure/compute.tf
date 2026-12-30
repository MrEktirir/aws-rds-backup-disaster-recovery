resource "aws_instance" "runner" {
  ami                         = data.aws_ssm_parameter.al2023_arm64.value
  instance_type               = "t4g.micro"
  subnet_id                   = aws_subnet.public.id
  vpc_security_group_ids      = [aws_security_group.runner.id]
  iam_instance_profile        = aws_iam_instance_profile.runner.name
  associate_public_ip_address = true

  root_block_device {
    volume_type           = "gp3"
    volume_size           = 8
    encrypted             = true
    delete_on_termination = true

    tags = {
      Name = "${var.resource_prefix}-runner-root"
    }
  }

  metadata_options {
    http_endpoint               = "enabled"
    http_tokens                 = "required"
    http_put_response_hop_limit = 1
  }

  credit_specification {
    cpu_credits = "standard"
  }

  user_data = <<-SCRIPT
    #!/bin/bash
    set -e

    systemctl enable --now amazon-ssm-agent

    dnf install -y postgresql16 python3-pip

    mkdir -p /opt/rds-backup-dr

    curl --fail --silent --show-error --retry 3 \
      https://truststore.pki.rds.amazonaws.com/global/global-bundle.pem \
      -o /opt/rds-backup-dr/global-bundle.pem

    touch /opt/rds-backup-dr/bootstrap-complete
  SCRIPT

  depends_on = [
    aws_iam_role_policy_attachment.runner_ssm,
    aws_route_table_association.public,
    aws_vpc_security_group_egress_rule.runner_https
  ]

  tags = {
    Name = "${var.resource_prefix}-runner"
  }
}
