# =====================================================================
# 1. NETWORK: read the default VPC and subnets (creates nothing)
# =====================================================================
data "aws_vpc" "default" {
  default = true
}

data "aws_subnets" "default" {
  filter {
    name   = "vpc-id"
    values = [data.aws_vpc.default.id]
  }
}

# =====================================================================
# 2. FIREWALL: outbound traffic only, no inbound
# =====================================================================
resource "aws_security_group" "batch" {
  name        = "${var.project}-batch"
  description = "Batch: egress only"
  vpc_id      = data.aws_vpc.default.id

  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }
}

# =====================================================================
# 3. LAUNCH TEMPLATE (optional): bigger root disk for large images
#    (GATK + DeepVariant images alone are ~16 GB; default disk ~30 GB)
# =====================================================================
resource "aws_launch_template" "batch" {
  count       = var.use_launch_template ? 1 : 0
  name_prefix = "${var.project}-batch-"

  block_device_mappings {
    device_name = "/dev/xvda"
    ebs {
      volume_size           = var.root_volume_gb
      volume_type           = "gp3"
      encrypted             = true
      delete_on_termination = true
    }
  }
}

# =====================================================================
# 4. COMPUTE ENVIRONMENT: how Batch rents machines
#    Spot is denied by an SCP in this account, so On-Demand only.
# =====================================================================
resource "aws_batch_compute_environment" "main" {
  name = "${var.project}-${lower(var.compute_type)}" # e.g. "germline-vb-ec2"
  type = "MANAGED"

  compute_resources {
    type                = var.compute_type
    allocation_strategy = var.compute_type == "SPOT" ? "SPOT_CAPACITY_OPTIMIZED" : "BEST_FIT_PROGRESSIVE"

    min_vcpus     = 0 # no jobs = no machines = no cost
    max_vcpus     = var.max_vcpus
    instance_type = var.instance_types

    subnets            = data.aws_subnets.default.ids
    security_group_ids = [aws_security_group.batch.id]
    instance_role      = aws_iam_instance_profile.ecs_instance.arn

    # Pin the ECS-optimized Amazon Linux 2023 AMI family explicitly
    ec2_configuration {
      image_type = "ECS_AL2023"
    }

    # Attach the launch template only when enabled
    dynamic "launch_template" {
      for_each = var.use_launch_template ? [1] : []
      content {
        launch_template_id = aws_launch_template.batch[0].id
        version            = aws_launch_template.batch[0].latest_version
      }
    }
  }

  # Create the new environment before destroying the old one (the queue uses it)
  lifecycle {
    create_before_destroy = true
  }
}

# =====================================================================
# 5. JOB QUEUE: where Nextflow submits jobs
# =====================================================================
resource "aws_batch_job_queue" "main" {
  name     = "${var.project}-queue"
  state    = "ENABLED"
  priority = 1

  compute_environment_order {
    order               = 1
    compute_environment = aws_batch_compute_environment.main.arn
  }
}

# =====================================================================
# 6. JOB DEFINITION for the Nextflow head job (the orchestrator)
# =====================================================================
resource "aws_batch_job_definition" "nextflow_head" {
  name = "${var.project}-nextflow-head"
  type = "container"

  # Batch expects container settings as a JSON string
  container_properties = jsonencode({
    image      = "nextflow/nextflow:26.10.5" # same version as laptop and CI
    jobRoleArn = aws_iam_role.nextflow_head.arn

    resourceRequirements = [
      { type = "VCPU", value = "2" },
      { type = "MEMORY", value = "6144" } # MiB, as a string
    ]

    environment = [
      # -resume cache in S3, so a new head job can continue a failed run
      { name = "NXF_CLOUDCACHE_PATH", value = "s3://${aws_s3_bucket.main.bucket}/nf-cache" },
      # Java heap below container memory to avoid an out-of-memory kill
      { name = "NXF_OPTS", value = "-Xms1g -Xmx4g" }
    ]

    # Default command: harmless smoke test; real runs override it
    command = ["nextflow", "info"]
  })
}
