# サイトのファイルを置く非公開のバケット
resource "aws_s3_bucket" "site" {
  bucket = var.bucket_name

  # 中身はGitHubのコードから作り直せるので、ファイルが残っていても destroy で消せるようにする
  force_destroy = true
}

resource "aws_s3_bucket_public_access_block" "site" {
  bucket = aws_s3_bucket.site.id

  block_public_acls       = true
  ignore_public_acls      = true
  block_public_policy     = true
  restrict_public_buckets = true
}
