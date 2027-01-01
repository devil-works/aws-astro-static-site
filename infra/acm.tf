# CloudFrontで使う証明書は us-east-1 に置く必要がある
provider "aws" {
  alias  = "us_east_1"
  region = "us-east-1"
}

resource "aws_acm_certificate" "site" {
  provider = aws.us_east_1

  domain_name       = var.domain
  validation_method = "DNS"
}

locals {
  cert_validation = tolist(aws_acm_certificate.site.domain_validation_options)[0]
}

# 検証用のCNAME。証明書の自動更新にも使われるので消さない
resource "aws_route53_record" "cert_validation" {
  zone_id = data.aws_route53_zone.site.zone_id
  name    = local.cert_validation.resource_record_name
  type    = local.cert_validation.resource_record_type
  ttl     = 300
  records = [local.cert_validation.resource_record_value]
}

# 証明書が発行されるまで待つ。作り直すとき、発行前の証明書をCloudFrontに渡さないため
resource "aws_acm_certificate_validation" "site" {
  provider = aws.us_east_1

  certificate_arn         = aws_acm_certificate.site.arn
  validation_record_fqdns = [aws_route53_record.cert_validation.fqdn]
}
