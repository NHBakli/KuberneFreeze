# Nightly shutdown, mirroring the school lab behaviour (and saving credits).
data "aws_iam_policy_document" "scheduler_assume" {
  statement {
    actions = ["sts:AssumeRole"]

    principals {
      type        = "Service"
      identifiers = ["scheduler.amazonaws.com"]
    }
  }
}

data "aws_iam_policy_document" "scheduler_stop" {
  statement {
    actions   = ["ec2:StopInstances"]
    resources = [for instance in aws_instance.node : instance.arn]
  }
}

resource "aws_iam_role" "scheduler" {
  count = var.nightly_stop.enabled ? 1 : 0

  name               = "${local.name}-nightly-stop"
  assume_role_policy = data.aws_iam_policy_document.scheduler_assume.json
}

resource "aws_iam_role_policy" "scheduler_stop" {
  count = var.nightly_stop.enabled ? 1 : 0

  name   = "stop-instances"
  role   = aws_iam_role.scheduler[0].id
  policy = data.aws_iam_policy_document.scheduler_stop.json
}

resource "aws_scheduler_schedule" "nightly_stop" {
  count = var.nightly_stop.enabled ? 1 : 0

  name                         = "${local.name}-nightly-stop"
  schedule_expression          = var.nightly_stop.schedule
  schedule_expression_timezone = var.nightly_stop.timezone

  flexible_time_window {
    mode = "OFF"
  }

  target {
    arn      = "arn:aws:scheduler:::aws-sdk:ec2:stopInstances"
    role_arn = aws_iam_role.scheduler[0].arn
    input    = jsonencode({ InstanceIds = [for instance in aws_instance.node : instance.id] })
  }
}
