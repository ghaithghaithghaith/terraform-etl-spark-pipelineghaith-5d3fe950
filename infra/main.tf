
# ─────────────────────────────────────────────────────────────────────────────
# Remote backend — state stored in S3, locking via DynamoDB
# (Provisioned by the bootstrap/ folder)
# ─────────────────────────────────────────────────────────────────────────────
terraform {
  backend "s3" {
    bucket         = "tfstate-etl-spark-pipelineghaith-z5ye8jxy"
    key            = "infra/terraform.tfstate"
    region         = "us-east-1"
    dynamodb_table = "tflock-etl-spark-pipelineghaith-z5ye8jxy"
    encrypt        = true
  }
}

terraform {
  required_version = ">= 1.5.0"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0"
    }
    random = {
      source  = "hashicorp/random"
      version = "~> 3.6"
    }
  }
}

provider "aws" {
  region = var.aws_region
}

resource "random_string" "suffix" {
  length  = 17
  upper   = false
  special = false
}

data "aws_caller_identity" "current" {}

resource "aws_s3_bucket" "data_bucket" {
  bucket        = "data-pipeline-${random_string.suffix.result}"
  force_destroy = true

  tags = {
    Name        = "data-pipeline-${random_string.suffix.result}"
    Environment = var.environment
    ManagedBy   = "Terraform"
  }
}

resource "aws_s3_bucket_versioning" "data_bucket" {
  bucket = aws_s3_bucket.data_bucket.id

  versioning_configuration {
    status = "Enabled"
  }
}

resource "aws_s3_bucket_server_side_encryption_configuration" "data_bucket" {
  bucket = aws_s3_bucket.data_bucket.id

  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm = "AES256"
    }
  }
}

resource "aws_s3_bucket_public_access_block" "data_bucket" {
  bucket                  = aws_s3_bucket.data_bucket.id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_s3_bucket" "scripts_bucket" {
  bucket        = "data-pipeline-scripts-${random_string.suffix.result}"
  force_destroy = true

  tags = {
    Name        = "data-pipeline-scripts-${random_string.suffix.result}"
    Environment = var.environment
    ManagedBy   = "Terraform"
  }
}

resource "aws_s3_bucket_versioning" "scripts_bucket" {
  bucket = aws_s3_bucket.scripts_bucket.id

  versioning_configuration {
    status = "Enabled"
  }
}

resource "aws_s3_bucket_server_side_encryption_configuration" "scripts_bucket" {
  bucket = aws_s3_bucket.scripts_bucket.id

  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm = "AES256"
    }
  }
}

resource "aws_s3_bucket_public_access_block" "scripts_bucket" {
  bucket                  = aws_s3_bucket.scripts_bucket.id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "local_file" "glue_test_script" {
  filename = "${path.module}/glue_test_script.py"
  content  = <<-EOF
print("Hello from TEST script")

def main():
    print("Hello from TEST script")

if __name__ == "__main__":
    main()
EOF
}

data "archive_file" "glue_test_script_zip" {
  type        = "zip"
  source_file = local_file.glue_test_script.filename
  output_path = "${path.module}/glue_test_script.zip"
}

resource "aws_s3_object" "glue_test_script" {
  bucket       = aws_s3_bucket.scripts_bucket.id
  key          = "glue/scripts/api-to-s3-etl-test.py"
  source       = local_file.glue_test_script.filename
  content_type = "text/x-python"
}

data "aws_iam_policy_document" "glue_assume_role" {
  statement {
    actions = ["sts:AssumeRole"]

    principals {
      type        = "Service"
      identifiers = ["glue.amazonaws.com"]
    }
  }
}

data "aws_iam_policy_document" "glue_s3_access" {
  statement {
    sid = "AllowListBuckets"
    actions = [
      "s3:ListBucket",
      "s3:GetBucketLocation"
    ]
    resources = [
      aws_s3_bucket.data_bucket.arn,
      aws_s3_bucket.scripts_bucket.arn
    ]
  }

  statement {
    sid = "AllowReadWriteDataBucket"
    actions = [
      "s3:GetObject",
      "s3:PutObject",
      "s3:DeleteObject"
    ]
    resources = [
      "${aws_s3_bucket.data_bucket.arn}/*"
    ]
  }

  statement {
    sid = "AllowReadScriptsBucket"
    actions = [
      "s3:GetObject"
    ]
    resources = [
      "${aws_s3_bucket.scripts_bucket.arn}/*"
    ]
  }
}

resource "aws_iam_role" "glue_job_role" {
  name               = "api-to-s3-etl-role-${random_string.suffix.result}"
  assume_role_policy = data.aws_iam_policy_document.glue_assume_role.json

  tags = {
    Name        = "api-to-s3-etl-role-${random_string.suffix.result}"
    Environment = var.environment
    ManagedBy   = "Terraform"
  }
}

resource "aws_iam_role_policy" "glue_job_policy" {
  name   = "api-to-s3-etl-policy-${random_string.suffix.result}"
  role   = aws_iam_role.glue_job_role.id
  policy = data.aws_iam_policy_document.glue_s3_access.json
}

resource "aws_iam_role_policy_attachment" "glue_service_role" {
  role       = aws_iam_role.glue_job_role.name
  policy_arn = "arn:aws:iam::aws:policy/service-role/AWSGlueServiceRole"
}

resource "aws_glue_job" "api_to_s3_etl" {
  name              = "api-to-s3-etl-${random_string.suffix.result}"
  role_arn          = aws_iam_role.glue_job_role.arn
  glue_version      = "5.0"
  number_of_workers = 2
  worker_type       = "G.1X"
  max_retries       = 0
  timeout           = 2880
  execution_class   = "STANDARD"

  command {
    name            = "glueetl"
    python_version  = "3"
    script_location = "s3://${aws_s3_bucket.scripts_bucket.bucket}/${aws_s3_object.glue_test_script.key}"
  }

  default_arguments = {
    "--job-language"                     = "python"
    "--enable-continuous-cloudwatch-log" = "true"
    "--enable-continuous-log-filter"     = "true"
    "--enable-metrics"                   = ""
    "--TempDir"                          = "s3://${aws_s3_bucket.scripts_bucket.bucket}/temp/"
    "--output_path"                      = "s3://${aws_s3_bucket.data_bucket.bucket}/output/"
    "--additional-python-modules"        = "requests"
  }

  execution_property {
    max_concurrent_runs = 1
  }

  depends_on = [
    aws_s3_bucket_versioning.data_bucket,
    aws_s3_bucket_versioning.scripts_bucket,
    aws_s3_object.glue_test_script,
    aws_iam_role_policy.glue_job_policy,
    aws_iam_role_policy_attachment.glue_service_role
  ]
}
