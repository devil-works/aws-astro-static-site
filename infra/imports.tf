# 既存のリソースを取り込むための一時的なファイル。取り込みが終わったら消す
variable "cert_arn" { type = string }
variable "cert_cname" { type = string }
variable "oac_id" { type = string }
variable "dist_id" { type = string }

import {
  to = aws_acm_certificate.site
  id = var.cert_arn
}

import {
  to = aws_route53_record.cert_validation
  id = "${data.aws_route53_zone.site.zone_id}_${var.cert_cname}_CNAME"
}

import {
  to = aws_cloudfront_origin_access_control.site
  id = var.oac_id
}

import {
  to = aws_cloudfront_function.index_rewrite
  id = "index-rewrite"
}

import {
  to = aws_cloudfront_distribution.site
  id = var.dist_id
}

import {
  to = aws_s3_bucket_policy.site
  id = var.bucket_name
}

import {
  for_each = toset(["A", "AAAA"])
  to       = aws_route53_record.alias[each.key]
  id       = "${data.aws_route53_zone.site.zone_id}_${var.domain}_${each.key}"
}
