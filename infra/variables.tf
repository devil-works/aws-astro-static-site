# 値は環境変数 TF_VAR_bucket_name で渡す
variable "bucket_name" {
  description = "サイトのファイルを置くS3バケットの名前"
  type        = string
}
