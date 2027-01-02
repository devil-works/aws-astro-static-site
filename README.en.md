[日本語](README.md) | English

# aws-astro-static-site

A hands-on project that publishes an Astro static site with S3, CloudFront, ACM, and Route 53.

Published at: `aws.devil-code.com`

I wrote up where I got stuck and the times I measured on my blog: [AWS SAA Hands-On: Publishing a Static Site (S3 + CloudFront)](https://devil-code.com/en/journal/dev/aws-static-site-s3-cloudfront/)

> **This site was shut down on 2027-01-02.** The domain above no longer shows it, and all of its AWS resources have been deleted. The screenshot below is a record of the site while it was live.

![The top page of aws.devil-code.com shows Hello World](docs/images/step6-top-ok.png)

*Taken when the site was confirmed live on 2027-01-02.*

> This is a translation of the [Japanese README](README.md). If the two differ, the Japanese version is correct.

## The problem

Publish a static site over HTTPS on a custom domain, while meeting these conditions.

- Keep the S3 bucket private, and block reads that bypass CloudFront.
- Keep DNS for the parent domain `devil-code.com` in Cloudflare, and manage only the subdomain in AWS.
- Serve subdirectory URLs such as `/about/`.

## Architecture

![Architecture diagram. Visitors resolve the name through Cloudflare DNS, which delegates to Route 53, whose alias records point to CloudFront over HTTPS. CloudFront uses an ACM certificate in us-east-1 and CloudFront Functions, and reads a private S3 bucket in Sydney with OAC-signed requests](docs/images/architecture.en.png)

*Uses the official AWS Architecture Icons (July 31, 2026 release). Editable SVG: [architecture.en.svg](docs/images/architecture.en.svg)*

## Why this design

| Chosen | Not chosen | Reason |
|---|---|---|
| Private S3 bucket + OAC | S3 static website hosting | The website endpoint does not support OAC, so the bucket could not stay private |
| Subdomain delegation to Route 53 + alias records | A single CNAME in Cloudflare | The CNAME is cheaper and simpler. This design was chosen to try out delegation and alias records |
| CloudFront Functions | Lambda@Edge | A lightweight function is enough to rewrite URLs. Lambda@Edge is also not available in the account used here |
| ACM certificate (us-east-1) | Importing an external certificate | It works directly with CloudFront and renews automatically |

## How to run it

To view the site locally, you need Node.js 22.23.4 or later (odd-numbered versions are not supported).

```bash
npm ci
npm run dev
```

To publish it on AWS, run the commands in the [guide](docs/hands-on.en.md) in order in AWS CloudShell.

## Managing and testing with Terraform

The setup in the guide can also be managed with the Terraform code in `infra/`. The running resources were imported into Terraform, and these two tests were run for real.

| Test | Result (measured on 2027-01-02) |
|---|---|
| Take the site down on purpose, then restore it with Terraform | Down 24 seconds after the deletion. `apply` took 43 seconds. Back 2 minutes 48 seconds after it finished |
| Destroy the whole setup, then rebuild it with Terraform | 4 minutes 41 seconds to destroy 11 resources, 4 minutes 14 seconds to create them. The site returned 200 4 minutes 57 seconds after creation started |

The commands and output are in the [lap 2 record](docs/terraform.en.md).

## Cost

These prices were checked against official sources on 2027-01-02. They are before any credits.

- **[Paid]** Route 53 hosted zone: $0.50 per month
- **[Paid]** Route 53 queries and S3: pay for what you use, which is tiny at this scale
- [Free tier] CloudFront, CloudFront Functions, and invalidation: $0 within the free tier
- [Free] ACM certificate, CloudShell, and alias records to CloudFront

Unit prices and sources are under "Estimated cost" in the [guide](docs/hands-on.en.md).

## Cleanup

The hosted zone is charged every month for as long as it exists. This site was cleaned up on 2027-01-02: Terraform destroyed the 11 resources, and then the NS records in Cloudflare, the hosted zone, and the bucket for the state file were deleted, in that order. The commands that were run are under ["Cleanup" in the lap 2 record](docs/terraform.en.md#cleanup). Delete the NS records in Cloudflare before the hosted zone.

To delete everything with the CLI alone, without Terraform, follow "Step 7: Cleanup" in the [guide](docs/hands-on.en.md) (not run on real AWS).
