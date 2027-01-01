variable "domain" {
  description = "サイトのドメイン（Route 53に委任済みのサブドメイン）"
  type        = string
  default     = "aws.devil-code.com"
}

# ホストゾーンは参照するだけで、Terraformの管理対象にしない。
# 作り直すとNSが変わり、Cloudflare側の登録もやり直しになるため、destroy しても残す
data "aws_route53_zone" "site" {
  name = var.domain
}

# CloudFront宛てのAlias（AはIPv4、AAAAはIPv6）
resource "aws_route53_record" "alias" {
  for_each = toset(["A", "AAAA"])

  zone_id = data.aws_route53_zone.site.zone_id
  name    = var.domain
  type    = each.key

  alias {
    name                   = aws_cloudfront_distribution.site.domain_name
    zone_id                = aws_cloudfront_distribution.site.hosted_zone_id
    evaluate_target_health = false
  }
}
