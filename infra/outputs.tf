output "data_bucket_name" {
  value = aws_s3_bucket.data_bucket.id
}

output "data_bucket_arn" {
  value = aws_s3_bucket.data_bucket.arn
}

output "scripts_bucket_name" {
  value = aws_s3_bucket.scripts_bucket.id
}

output "scripts_bucket_arn" {
  value = aws_s3_bucket.scripts_bucket.arn
}

output "glue_test_script_s3_uri" {
  value = "s3://${aws_s3_bucket.scripts_bucket.bucket}/${aws_s3_object.glue_test_script.key}"
}

output "glue_job_name" {
  value = aws_glue_job.api_to_s3_etl.id
}

output "glue_job_arn" {
  value = aws_glue_job.api_to_s3_etl.arn
}

output "glue_job_role_name" {
  value = aws_iam_role.glue_job_role.name
}

output "glue_job_role_arn" {
  value = aws_iam_role.glue_job_role.arn
}

output "glue_job_role_unique_id" {
  value = aws_iam_role.glue_job_role.unique_id
}

output "random_suffix" {
  value = random_string.suffix.result
}
