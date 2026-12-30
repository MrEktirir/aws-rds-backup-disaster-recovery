resource "aws_iam_role" "runner" {
  name = "${var.resource_prefix}-runner-role"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"

    Statement = [{
      Effect = "Allow"

      Principal = {
        Service = "ec2.amazonaws.com"
      }

      Action = "sts:AssumeRole"
    }]
  })
}

resource "aws_iam_role_policy_attachment" "runner_ssm" {
  role       = aws_iam_role.runner.name
  policy_arn = "arn:aws:iam::aws:policy/AmazonSSMManagedInstanceCore"
}

resource "aws_iam_instance_profile" "runner" {
  name = "${var.resource_prefix}-runner-profile"
  role = aws_iam_role.runner.name
}

resource "aws_iam_role_policy" "runner_database_secret" {
  name = "${var.resource_prefix}-database-secret"
  role = aws_iam_role.runner.id

  policy = jsonencode({
    Version = "2012-10-17"

    Statement = [{
      Effect = "Allow"

      Action = [
        "secretsmanager:GetSecretValue",
        "secretsmanager:DescribeSecret"
      ]

      Resource = aws_db_instance.source.master_user_secret[0].secret_arn
    }]
  })
}
