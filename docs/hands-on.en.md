[日本語](hands-on.md) | English

# Guide: Publish an Astro static site on AWS (lap 1, CLI)

This guide publishes an Astro site at `https://aws.devil-code.com` using S3, CloudFront, ACM, and Route 53.

> This is a translation of the [Japanese guide](hands-on.md). If the two differ, the Japanese version is correct. The screenshots show the Japanese console, so each one has an English description.

> **Status of this guide (as of 2027-01-02)**
> Steps 0 to 6 are done, and the site was confirmed live at `aws.devil-code.com` on 2027-01-02. **The site was shut down on 2027-01-02, and all of its AWS resources were deleted.** Step 6 keeps the screenshots and results from when it was live. The commands in step 7 (cleanup) have **not been run on real AWS** (they were only tested in a mock AWS environment, moto). The actual cleanup was done with Terraform in lap 2. → [Lap 2 record](terraform.en.md)

## Where the work happens

There is no copy of the repository on a local computer. GitHub holds the source of truth.

| Step | Where |
|---|---|
| 1 | AWS console and Cloudflare dashboard |
| 2 to 7 | AWS CloudShell (the terminal inside the console). Step 3 can also be done in the console. Step 7 also uses the Cloudflare dashboard |

## Account type used here ("project" type)

This hands-on uses the "project" type of AWS account that the new sign-up flow creates. It differs from a traditional account in these ways.

| Difference | What this guide does |
|---|---|
| The account is fixed to one Region. This one uses **Sydney (ap-southeast-2)** | S3 and CloudShell run in Sydney |
| The ACM console cannot open us-east-1 | The certificate is issued with the CLI from CloudShell (step 2) |
| AWS WAF cannot be used with CloudFront | WAF stays off. The flat-rate plans require WAF, so this guide uses pay-as-you-go pricing (step 4) |
| Exportable certificates cannot be issued | Not needed here, so there is no impact |

CloudFront and Route 53 are global services, so they work from the console as usual.

> **Do not choose "Activate advanced features".** It cannot be undone, and the spend limit stops being available.

References: [Project Regions](https://docs.aws.amazon.com/accounts/latest/reference/project-regions.html) / [Policies applied to projects](https://docs.aws.amazon.com/accounts/latest/reference/scps-and-rcps-for-projects.html) / [Activating advanced features](https://docs.aws.amazon.com/accounts/latest/reference/activate-advanced-features.html)

## Progress

| Step | What | Price | Status |
|---|---|---|---|
| 0 | Create the Astro site | — | Done (2027-01-02) |
| 1 | Route 53 hosted zone and delegation | **[Paid]** | Done (2027-01-02) |
| 2 | ACM certificate | [Free] | Done (2027-01-02) |
| 3 | S3 bucket | **[Paid]** | Done (2027-01-02) |
| 4 | CloudFront + OAC | [Free tier] | Done (2027-01-02) |
| 5 | Route 53 alias records | [Free] | Done (2027-01-02) |
| 6 | Build and deploy, then reproduce and fix the 403 | **[Paid]** | Done (2027-01-02) |
| 7 | Cleanup | — | The commands in this step were not run. Cleanup was done with Terraform (2027-01-02, [lap 2 record](terraform.en.md)) |

## Architecture

![Architecture diagram. Visitors resolve the name through Cloudflare DNS, which delegates to Route 53, whose alias records point to CloudFront over HTTPS. CloudFront uses an ACM certificate in us-east-1 and CloudFront Functions, and reads a private S3 bucket in Sydney with OAC-signed requests](images/architecture.en.png)

*Uses the official AWS Architecture Icons (July 31, 2026 release). Editable SVG: [architecture.en.svg](images/architecture.en.svg)*

## Estimated cost (checked against official sources on 2027-01-02)

This guide uses three price labels.

- **[Paid]** Charged from the first use
- **[Free tier]** Free within the allowance, charged beyond it
- **[Free]** Not charged when used as described here

| Label | Service | Cost | Step |
|---|---|---|---|
| **[Paid]** | Route 53 hosted zone | $0.50 per month, not prorated. Free if deleted within 12 hours of creation (queries are charged separately) | 1 |
| **[Paid]** | Route 53 queries | $0.40 per million. Alias queries to CloudFront are free | 1, 5 |
| **[Paid]** | S3 (Sydney Region) | Storage is $0.025 per GB per month. PUT and similar requests are $0.0055 per 1,000. GET and similar requests are $0.0044 per 10,000 | 3, 6 |
| [Free tier] | CloudFront (pay-as-you-go) | Free up to 1 TB and 10 million requests per month | 4 |
| [Free tier] | CloudFront Functions | Free up to 2 million invocations per month, then $0.10 per million | 6 |
| [Free tier] | CloudFront invalidation | Free up to 1,000 paths per month. `/*` counts as one path | 6 |
| [Free] | ACM certificate | Free when used with CloudFront | 2 |
| [Free] | CloudShell | The shell itself is free. S3 and other services used from it are charged separately | 2 to 7 |

The site has only a few files, so S3 costs very little. The main cost is $0.50 per month for the hosted zone. The labels show prices before any credits are applied, even for accounts that have free tier credits.

Sources: [Route 53](https://aws.amazon.com/route53/pricing/) / [ACM](https://aws.amazon.com/certificate-manager/pricing/) / [CloudFront](https://aws.amazon.com/cloudfront/faqs/) / [invalidation](https://docs.aws.amazon.com/AmazonCloudFront/latest/DeveloperGuide/PayingForInvalidation.html) / [CloudShell](https://aws.amazon.com/cloudshell/pricing/) / S3 and CloudFront Functions prices come from the public [AWS Price List](https://docs.aws.amazon.com/awsaccountbilling/latest/aboutv2/using-the-aws-price-list-bulk-api.html) data

## Keeping the public repository safe

- Never write access keys, passwords, the 12-digit AWS account ID, or any ARN that contains it.
- Keep real values such as the bucket name and distribution ID in `~/handson/env.sh` on CloudShell, outside the repository.
- Check the contents with `git status` and `git diff --cached` before each push.

---

## Step 0: Create the Astro site (done)

The site has two pages and is based on Astro's official `minimal` template.

| File | Role |
|---|---|
| `src/pages/index.astro` | Top page (Hello World) |
| `src/pages/about.astro` | `/about/`. Used to reproduce the 403 in step 6 |
| `astro.config.mjs` | Sets `site` to the public URL |
| `.nvmrc` | Node.js version to use (24.x) |

**Done when:** `npm run build` creates `dist/index.html` and `dist/about/index.html`. → Confirmed

## Preparation: Set up variables in CloudShell [Free]

Check that the Region at the top right of the console is Sydney, then open CloudShell from the icon at the top. CloudShell uses your console sign-in, so you do not need to create access keys.

Run this once, the first time only.

```bash
mkdir -p ~/handson
cat > ~/handson/env.sh <<'EOS'
export AWS_PAGER=""
export AWS_REGION=ap-southeast-2
DOMAIN=aws.devil-code.com
save() {
  case "${!1}" in
    ""|None) echo "Could not get $1" ;;
    *) echo "$1='${!1}'" >> ~/handson/env.sh ;;
  esac
}
EOS
source ~/handson/env.sh
```

- `AWS_PAGER=""`: stops long output from pausing the screen.
- `AWS_REGION`: makes Sydney the target for commands that do not name a Region.
- `save NAME`: appends the ID of something you created to `env.sh`, and warns you if the value is empty.

**Whenever you reopen CloudShell, run this first.** It restores every saved ID.

```bash
source ~/handson/env.sh
```

> `env.sh` will hold ARNs that contain your account ID. Keep it outside the repository (`~/handson`), and do not show its contents when sharing your screen. The commands in this guide limit their output so that the account ID is not displayed.

Run each "create" command only once. Running it twice either creates a duplicate or fails.

## Step 1: Route 53 hosted zone and delegation [Paid] (done)

> **Paid:** A hosted zone costs $0.50 per month from the moment you create it. It is free if you delete it within 12 hours.

This step was done in the console. The equivalent CLI command is shown below.

1. In Route 53, open "Create hosted zone".
2. Enter `aws.devil-code.com` as the domain name, choose "Public hosted zone", and create it.
3. Note the four values of the NS record. Do not change the NS and SOA records that are there from the start.

   ![Route 53 shows the new hosted zone for aws.devil-code.com with two records, NS and SOA](images/step1-route53-hosted-zone.png)

   *The hosted zone right after creation. The four values in the NS row go into Cloudflare next.*

4. In Cloudflare, open "DNS" → "Records" for `devil-code.com`.
5. Add the four values one at a time, with type `NS` and name `aws`.

   ![The Cloudflare DNS record list shows four NS records named aws](images/step1-cloudflare-ns.png)

   *Cloudflare after adding the records. Only the table header and the four `aws` rows are shown. Other records are left out.*

<details>
<summary>Creating it with the CLI (do not run this if the zone already exists, or you will have two)</summary>

```text
aws route53 create-hosted-zone --name "$DOMAIN" \
  --caller-reference "$(date +%s)" \
  --query 'DelegationSet.NameServers' --output text
```

`--caller-reference` is a unique string that prevents the same request from running twice. The Cloudflare records are still added in the dashboard.

</details>

Look up the ID of the hosted zone and save it. Later steps use it.

```bash
ZONE_ID=$(aws route53 list-hosted-zones-by-name --dns-name "$DOMAIN" \
  --query "HostedZones[?Name=='$DOMAIN.'].Id | [0]" --output text)
save ZONE_ID
echo "$ZONE_ID"
```

**Check:** The four Route 53 name servers are returned. → Confirmed

```bash
curl -s "https://dns.google/resolve?name=$DOMAIN&type=NS" | jq -r '.Answer[].data'
```

**Alternative:** A single CNAME in Cloudflare would also publish the site, with no hosted zone fee. This guide uses Route 53 in order to try out alias records and delegation.

Reference: [Cloudflare: Delegate subdomains](https://developers.cloudflare.com/dns/manage-dns-records/how-to/subdomains-outside-cloudflare/)

## Step 2: ACM certificate [Free] (done)

A certificate used by CloudFront must be in **US East (N. Virginia), us-east-1**. Only this step adds `--region us-east-1`.

1. Request a certificate. If one is already issued or pending validation, use it instead of creating another.

   ```bash
   CERT_ARN=$(aws acm list-certificates --region us-east-1 \
     --query "CertificateSummaryList[?DomainName=='$DOMAIN'].CertificateArn | [0]" --output text)
   if [ "$CERT_ARN" = None ]; then
     CERT_ARN=$(aws acm request-certificate --region us-east-1 \
       --domain-name "$DOMAIN" --validation-method DNS \
       --query CertificateArn --output text)
   fi
   save CERT_ARN
   ```

   No output means success. `--validation-method DNS` proves that you own the domain by checking that you can add a given CNAME to its DNS.

2. Wait about 10 seconds, then create the validation CNAME in Route 53.

   ```bash
   aws acm describe-certificate --region us-east-1 --certificate-arn "$CERT_ARN" \
     --query 'Certificate.DomainValidationOptions[0].ResourceRecord' --output json |
   jq '{Changes: [{Action: "UPSERT", ResourceRecordSet:
        {Name, Type, TTL: 300, ResourceRecords: [{Value}]}}]}' > ~/handson/validation.json

   aws route53 change-resource-record-sets --hosted-zone-id "$ZONE_ID" \
     --change-batch file://$HOME/handson/validation.json \
     --query 'ChangeInfo.Status' --output text
   ```

   This reads the CNAME that ACM asks for, reshapes it into the JSON that Route 53 expects, and registers it. `UPSERT` means "create it if missing, overwrite it if present". `PENDING` means the request was accepted.

3. Wait for the certificate to be issued.

   ```bash
   aws acm wait certificate-validated --region us-east-1 --certificate-arn "$CERT_ARN" && echo Issued
   ```

**Check:** The output shows `ISSUED`.

```bash
aws acm describe-certificate --region us-east-1 --certificate-arn "$CERT_ARN" \
  --query 'Certificate.[DomainName,Status]' --output text
```

![CloudShell running the certificate request, the validation CNAME registration, and the wait, ending with a message that the certificate was issued](images/step2-acm-issued.png)

*The screen from the actual run. 「発行済み」 means "Issued". These are earlier versions of the commands, so they look slightly different but do the same thing.*

- Validation can take up to 30 minutes. In this run, the certificate was issued within 2 minutes of adding the CNAME. If validation does not finish within 72 hours, it fails and you must request a new certificate.
- Keep the validation CNAME. ACM uses it for automatic renewal.

Reference: [ACM: DNS validation](https://docs.aws.amazon.com/acm/latest/userguide/dns-validation.html)

## Step 3: S3 bucket [Paid] (done)

> **Paid:** You pay for the storage and requests you use. For a site this small, the cost is tiny.

1. Create the bucket. Bucket names must be unique worldwide, so the name includes the date and a random number.

   ```bash
   BUCKET="aws-devil-code-com-$(date +%Y%m%d)-$RANDOM"
   aws s3api create-bucket --bucket "$BUCKET" \
     --create-bucket-configuration LocationConstraint="$AWS_REGION" > /dev/null &&
   save BUCKET && echo "$BUCKET"
   ```

   `LocationConstraint` is the Region where the bucket is created. A CloudFront origin can be in any Region.

2. Turn on all four Block Public Access settings. They are on by default for new buckets, but this makes it explicit.

   ```bash
   aws s3api put-public-access-block --bucket "$BUCKET" \
     --public-access-block-configuration \
     BlockPublicAcls=true,IgnorePublicAcls=true,BlockPublicPolicy=true,RestrictPublicBuckets=true
   ```

<details>
<summary>Creating it in the console (instead of 1 and 2 above)</summary>

Use these settings in "Create bucket" in S3.

| Setting | Value |
|---|---|
| Region | Asia Pacific (Sydney) ap-southeast-2 |
| Bucket type | General purpose |
| Bucket namespace | Global namespace |
| Bucket name | A name that is unique worldwide. Use only lowercase letters, numbers, and hyphens |
| Object Ownership | ACLs disabled |
| Block all public access | On |
| Bucket Versioning | Disabled |
| Encryption | SSE-S3 (the default) |
| Static website hosting | Leave off (this is on the Properties tab after creation) |

The console recommends the account regional namespace, but that puts your account ID at the end of the bucket name. This guide publishes its screens and code, so it uses the global namespace (reference: [Bucket namespaces](https://docs.aws.amazon.com/AmazonS3/latest/userguide/gpbucketnamespaces.html)).

![Bucket creation screen with Sydney, General purpose, and Global namespace selected](images/step3-s3-general.png)

![Block all public access is on, and Bucket Versioning is disabled](images/step3-s3-block-public-access.png)

*Parts of the settings screen before creation: Region and name, then Block Public Access and versioning.*

After creating the bucket, check at the bottom of the Properties tab that static website hosting is disabled. The console suggests Amplify, but this guide does not use it because the goal is to learn by combining S3 and CloudFront yourself.

![S3 static website hosting is shown as disabled](images/step3-s3-website-hosting-off.png)

Then save the bucket name in CloudShell. This looks for a bucket whose name starts with `aws-devil-code-com`.

```text
BUCKET=$(aws s3api list-buckets \
  --query "Buckets[?starts_with(Name,'aws-devil-code-com')].Name | [0]" --output text)
save BUCKET; echo "$BUCKET"
```

</details>

**Check:** All four settings are `true`, and the Region is `ap-southeast-2`.

```bash
aws s3api get-public-access-block --bucket "$BUCKET" --query PublicAccessBlockConfiguration
aws s3api get-bucket-location --bucket "$BUCKET" --output text
```

![CloudShell shows all four Block Public Access settings as true and the Region as ap-southeast-2](images/step3-s3-verified.png)

*The screen from the actual run. The bucket was created in the console, then its name was saved and checked in CloudShell.*

**Alternative:** S3 website hosting resolves `index.html` in subdirectories, but its endpoint does not support OAC. This guide puts keeping the bucket private first.

## Step 4: CloudFront + OAC [Free tier] (done)

> **Free tier:** You are charged beyond 1 TB or 10 million requests per month.

1. Create an OAC (origin access control). It makes CloudFront sign its requests to S3.

   ```bash
   OAC_ID=$(aws cloudfront create-origin-access-control \
     --origin-access-control-config \
     Name=aws-devil-code-com,SigningProtocol=sigv4,SigningBehavior=always,OriginAccessControlOriginType=s3 \
     --query 'OriginAccessControl.Id' --output text)
   save OAC_ID; echo "$OAC_ID"
   ```

2. Create the distribution's configuration file.

   ```bash
   cat > ~/handson/dist.json <<EOS
   {
     "CallerReference": "handson-$(date +%s)",
     "Comment": "aws.devil-code.com",
     "Enabled": true,
     "IsIPV6Enabled": true,
     "HttpVersion": "http2and3",
     "DefaultRootObject": "index.html",
     "Aliases": { "Quantity": 1, "Items": ["$DOMAIN"] },
     "ViewerCertificate": {
       "ACMCertificateArn": "$CERT_ARN",
       "SSLSupportMethod": "sni-only",
       "MinimumProtocolVersion": "TLSv1.2_2021"
     },
     "Origins": {
       "Quantity": 1,
       "Items": [{
         "Id": "s3",
         "DomainName": "$BUCKET.s3.$AWS_REGION.amazonaws.com",
         "OriginAccessControlId": "$OAC_ID",
         "S3OriginConfig": { "OriginAccessIdentity": "" }
       }]
     },
     "DefaultCacheBehavior": {
       "TargetOriginId": "s3",
       "ViewerProtocolPolicy": "redirect-to-https",
       "CachePolicyId": "658327ea-f89d-4fab-a63d-7e88639e58f6",
       "Compress": true
     }
   }
   EOS
   jq -e . ~/handson/dist.json > /dev/null && echo JSON is valid
   ```

   | Setting | Meaning |
   |---|---|
   | `DefaultRootObject` | The file returned for `/`. A leading `/` in this value causes a 403 |
   | `Aliases` and `ViewerCertificate` | The custom domain and the certificate from step 2 |
   | `OriginAccessControlId` | The OAC created in 1 |
   | Empty `OriginAccessIdentity` | The older OAI method is not used |
   | `ViewerProtocolPolicy` | Redirects HTTP requests to HTTPS |
   | `CachePolicyId` | The AWS managed policy `CachingOptimized`. It caches for 24 hours by default |

   AWS WAF is not set, because project-type accounts cannot use it with CloudFront. There is no flat-rate plan either, so pricing is pay-as-you-go.

3. Create the distribution.

   ```bash
   DIST_ID=$(aws cloudfront create-distribution \
     --distribution-config file://$HOME/handson/dist.json \
     --query 'Distribution.Id' --output text)
   save DIST_ID; echo "$DIST_ID"
   ```

4. Allow only this distribution to read the bucket.

   ```bash
   DIST_ARN=$(aws cloudfront get-distribution --id "$DIST_ID" --query 'Distribution.ARN' --output text)
   jq -n --arg bucket "$BUCKET" --arg arn "$DIST_ARN" '{
     Version: "2012-10-17",
     Statement: [{
       Sid: "AllowCloudFrontServicePrincipalReadOnly",
       Effect: "Allow",
       Principal: {Service: "cloudfront.amazonaws.com"},
       Action: "s3:GetObject",
       Resource: "arn:aws:s3:::\($bucket)/*",
       Condition: {StringEquals: {"AWS:SourceArn": $arn}}
     }]
   }' > ~/handson/policy.json
   aws s3api put-bucket-policy --bucket "$BUCKET" --policy file://$HOME/handson/policy.json && echo OK
   ```

   Without `Condition`, someone else's CloudFront distribution might also be able to read the bucket.

5. Wait for the change to reach edge locations worldwide.

   ```bash
   aws cloudfront wait distribution-deployed --id "$DIST_ID" && echo Deployed
   ```

**Check:** The status is `Deployed`, the domain is `aws.devil-code.com`, and the OAC ID matches the one from 1.

```bash
aws cloudfront get-distribution --id "$DIST_ID" --output json \
  --query 'Distribution.{Status:Status,Alias:DistributionConfig.Aliases.Items[0],OAC:DistributionConfig.Origins.Items[0].OriginAccessControlId}'
```

Result from the actual run:

```json
{
    "Status": "Deployed",
    "Alias": "aws.devil-code.com",
    "OAC": "E1WOYN13GXC96W"
}
```

Step 6 checks that the site displays. AWS blocks new distributions when the account is close to its spend limit.

References: [Restricting access to an S3 origin](https://docs.aws.amazon.com/AmazonCloudFront/latest/DeveloperGuide/private-content-restricting-access-to-s3.html) / [Default root object](https://docs.aws.amazon.com/AmazonCloudFront/latest/DeveloperGuide/DefaultRootObject.html) / [Managed cache policies](https://docs.aws.amazon.com/AmazonCloudFront/latest/DeveloperGuide/using-managed-cache-policies.html) / [Flat-rate plans](https://docs.aws.amazon.com/AmazonCloudFront/latest/DeveloperGuide/flat-rate-pricing-plan.html)

## Step 5: Route 53 alias records [Free] (done)

> Alias queries to CloudFront are free. The hosted zone fee is the one described in step 1.

This makes queries for `aws.devil-code.com` return CloudFront's IP addresses. A is for IPv4 and AAAA is for IPv6.

```bash
DIST_DOMAIN=$(aws cloudfront get-distribution --id "$DIST_ID" --query 'Distribution.DomainName' --output text)
save DIST_DOMAIN

jq -n --arg name "$DOMAIN" --arg target "$DIST_DOMAIN" '{
  Changes: [("A", "AAAA") | {
    Action: "UPSERT",
    ResourceRecordSet: {
      Name: $name, Type: .,
      AliasTarget: {HostedZoneId: "Z2FDTNDATAQYW2", DNSName: $target, EvaluateTargetHealth: false}
    }
  }]
}' > ~/handson/alias.json

aws route53 change-resource-record-sets --hosted-zone-id "$ZONE_ID" \
  --change-batch file://$HOME/handson/alias.json \
  --query 'ChangeInfo.Status' --output text
```

- `Z2FDTNDATAQYW2` is the fixed ID used for every alias to CloudFront. It is not your own hosted zone ID.
- A CNAME cannot be placed at the top of a hosted zone (`aws.devil-code.com` itself). An alias can.

**Check:** Both types return IP addresses.

```bash
for type in A AAAA; do
  echo "== $type"
  curl -s "https://dns.google/resolve?name=$DOMAIN&type=$type" | jq -r '.Answer[]?.data'
done
```

Result from the actual run:

```text
== A
3.175.115.123
3.175.115.118
3.175.115.13
3.175.115.37
== AAAA
2600:9000:2927:5200:1c:d7e3:c580:93a1
(7 more)
```

Reference: [AliasTarget](https://docs.aws.amazon.com/Route53/latest/APIReference/API_AliasTarget.html)

## Step 6: Build and deploy, then reproduce and fix the 403 [Paid] (done)

> **Paid:** Uploads to S3 are charged by number of requests (a tiny amount).
> **Free tier:** Invalidation is free up to 1,000 paths per month, and CloudFront Functions up to 2 million invocations per month.

### 6-1. Prepare the repository and Node.js (first time only)

```bash
cd ~
[ -d aws-astro-static-site ] || git clone https://github.com/devil-works/aws-astro-static-site.git
cd ~/aws-astro-static-site && git pull -q

node -e 'const [a,b,c]=process.versions.node.split(".").map(Number);
process.exit(a%2==0&&(a>22||a==22&&(b>23||b==23&&c>=4))?0:1)' || {
  curl -s -o- https://raw.githubusercontent.com/nvm-sh/nvm/v0.42.0/install.sh | bash > /dev/null
  . ~/.nvm/nvm.sh
  nvm install
}
node --version
```

Astro needs an even-numbered Node.js version, 22.23.4 or later. nvm installs the version in `.nvmrc` (24.x) only if the preinstalled one does not qualify.

### 6-2. Build and upload to S3

```bash
cd ~/aws-astro-static-site
npm ci --cache /tmp/npm-cache
npm run build
aws s3 sync dist/ "s3://$BUCKET/" --delete --dryrun
```

`--dryrun` only shows what would happen. `--delete` removes files that exist only in the bucket, so read the output first. If it looks right, run the real commands.

```bash
aws s3 sync dist/ "s3://$BUCKET/" --delete
aws cloudfront create-invalidation --distribution-id "$DIST_ID" --paths "/*" \
  --query 'Invalidation.Status' --output text
```

`create-invalidation` clears old copies from the CloudFront cache.

- CloudShell has 1 GB of persistent storage. The npm cache goes in `/tmp`, which is cleared when the session ends, to save space.
- The session ends after 20 to 30 minutes without activity. Files in `$HOME` remain, so continue from `source ~/handson/env.sh`.
- After the site is updated, run `git pull` first.

### 6-3. See it fail on purpose

```bash
for path in / /about/ /about; do
  printf '%-8s %s\n' "$path" "$(curl -s -o /dev/null -w '%{http_code}' "https://$DOMAIN$path")"
done
```

Expected: `/` returns 200, while `/about/` and `/about` return 403. The default root object does not apply to subdirectories, and S3 has no object named `about/`. Without permission to list the bucket (`s3:ListBucket`), S3 reports a missing object as 403 instead of 404.

![The top page of aws.devil-code.com shows Hello World](images/step6-top-ok.png)

![Opening /about/ shows AccessDenied](images/step6-about-403.png)

*Before the fix. The top page displays, but `/about/` returns AccessDenied.*

Opening the S3 URL directly also returns AccessDenied. This one is **intended**: it shows that reads that bypass CloudFront are blocked.

![Opening the S3 URL directly shows AccessDenied](images/step6-s3-direct-403.png)

*Opening a file in the bucket directly. The request ID and similar details are left out.*

### 6-4. Fix it

Use CloudFront Functions to rewrite `/about/` to `/about/index.html` before the request goes to S3.

1. Write the function. Fill in the two `____` blanks yourself.

   ```bash
   cat > ~/handson/index-rewrite.js <<'EOS'
   async function handler(event) {
     var request = event.request;
     var uri = request.uri;

     if (uri.endsWith('/')) {
       request.uri += '____';   // 1: what to append for /about/ ?
     } else if (!uri.includes('.')) {
       request.uri += '____';   // 2: what to append for /about ?
     }
     return request;
   }
   EOS
   vi ~/handson/index-rewrite.js
   ```

   In vi, press `i` to start typing. Press `Esc`, then type `:wq` and press `Enter` to save and close.

   A common mistake: `+=` **appends to the end** of the current URL. If you append `/about/index.html` to `/about`, you get `/about/about/index.html`.

   <details>
   <summary>Answer</summary>

   Blank 1 is `index.html`, and blank 2 is `/index.html`. This command fills them in.

   ```text
   sed -i "/1:/s#____#index.html#; /2:/s#____#/index.html#" ~/handson/index-rewrite.js
   ```

   Based on the official sample: [CloudFront Functions: Add index.html](https://docs.aws.amazon.com/AmazonCloudFront/latest/DeveloperGuide/example_cloudfront_functions_url_rewrite_single_page_apps_section.html)

   </details>

2. Register the function and test it with three URLs. At this point it is only in the DEVELOPMENT stage and does not affect the site. If you edit the function, run the same commands again to overwrite and retest it.

   ```bash
   source ~/handson/env.sh
   FN=index-rewrite
   FN_ARGS=(--name "$FN" --function-config "Comment=$FN,Runtime=cloudfront-js-2.0"
     --function-code "fileb://$HOME/handson/index-rewrite.js")
   if ETAG=$(aws cloudfront describe-function --name "$FN" --query ETag --output text 2>/dev/null); then
     aws cloudfront update-function --if-match "$ETAG" "${FN_ARGS[@]}" > /dev/null
   else
     aws cloudfront create-function "${FN_ARGS[@]}" > /dev/null
   fi

   ETAG=$(aws cloudfront describe-function --name "$FN" --query ETag --output text)
   for path in /about/ /about /favicon.svg; do
     jq -n --arg uri "$path" '{version: "1.0", context: {eventType: "viewer-request"},
       viewer: {ip: "198.51.100.1"},
       request: {method: "GET", uri: $uri, querystring: {}, headers: {}, cookies: {}}}' > ~/handson/event.json
     printf '%-13s → ' "$path"
     aws cloudfront test-function --name "$FN" --if-match "$ETAG" \
       --event-object "fileb://$HOME/handson/event.json" --output json |
     jq -r '.TestResult | if (.FunctionErrorMessage // "") != "" then "Error: " + .FunctionErrorMessage
       else (.FunctionOutput | fromjson | .request.uri) end'
   done
   ```

   The test passes if `/about/` and `/about` become `/about/index.html`, and `/favicon.svg` stays the same.

   `ETAG` confirms that nothing has changed since the version you last read. CloudFront requires it for updates and deletions.

3. Publish the function and associate it with the distribution. Wait for the deployment, then clear the cached 403 responses.

   ```bash
   aws cloudfront publish-function --name "$FN" --if-match "$ETAG" \
     --query 'FunctionSummary.FunctionMetadata.Stage' --output text
   FN_ARN=$(aws cloudfront describe-function --name "$FN" --stage LIVE \
     --query 'FunctionSummary.FunctionMetadata.FunctionARN' --output text)

   ETAG=$(aws cloudfront get-distribution-config --id "$DIST_ID" --query ETag --output text)
   aws cloudfront get-distribution-config --id "$DIST_ID" --query DistributionConfig --output json |
   jq --arg arn "$FN_ARN" '.DefaultCacheBehavior.FunctionAssociations =
     {Quantity: 1, Items: [{EventType: "viewer-request", FunctionARN: $arn}]}' > ~/handson/dist-new.json
   aws cloudfront update-distribution --id "$DIST_ID" --if-match "$ETAG" \
     --distribution-config "file://$HOME/handson/dist-new.json" \
     --query 'Distribution.Status' --output text
   aws cloudfront wait distribution-deployed --id "$DIST_ID" && echo Deployed

   INV_ID=$(aws cloudfront create-invalidation --distribution-id "$DIST_ID" --paths "/*" \
     --query 'Invalidation.Id' --output text)
   aws cloudfront wait invalidation-completed --distribution-id "$DIST_ID" --id "$INV_ID" && echo Cache cleared
   ```

   `update-distribution` replaces the whole configuration, so this fetches the current one, adds only the function, and sends it back.

**Check:** The first three URLs return 200, and only direct access to S3 returns 403.

```bash
for url in "https://$DOMAIN/" "https://$DOMAIN/about/" "https://$DOMAIN/about" \
  "https://$BUCKET.s3.$AWS_REGION.amazonaws.com/index.html"; do
  echo "$(curl -s -o /dev/null -w '%{http_code}' "$url") $url"
done
```

Result from the actual run:

```text
200 https://aws.devil-code.com/
200 https://aws.devil-code.com/about/
200 https://aws.devil-code.com/about
403 https://aws-devil-code-com-20270102.s3.ap-southeast-2.amazonaws.com/index.html
```

![After the fix, /about/ shows the About heading and a link to the top page](images/step6-about-ok.png)

*The page at `https://aws.devil-code.com/about/` after the fix. It was captured with browser automation, so there is no address bar.*

References: [CloudShell limits](https://docs.aws.amazon.com/cloudshell/latest/userguide/limits.html) / [CloudShell environment](https://docs.aws.amazon.com/cloudshell/latest/userguide/vm-specs.html) / [Associating a function](https://docs.aws.amazon.com/AmazonCloudFront/latest/DeveloperGuide/associate-function.html)

## Step 7: Cleanup (stop the charges)

> **The commands in this step have not been run on real AWS.** The actual cleanup used Terraform `destroy` and the CLI. The commands that were run and their results are under ["Cleanup" in the lap 2 record](terraform.en.md#cleanup).

This site will be shut down at the end of the hands-on, so do this last. **Deletion cannot be undone.** The hosted zone costs $0.50 every month for as long as it exists.

1. Run `source ~/handson/env.sh` and check what will be deleted.

   ```bash
   source ~/handson/env.sh
   echo "Domain: $DOMAIN / Bucket: $BUCKET / Distribution: $DIST_ID / Zone: $ZONE_ID"
   ```

   If any value is empty, do not continue.

2. Delete the A and AAAA records.

   ```bash
   aws route53 list-resource-record-sets --hosted-zone-id "$ZONE_ID" --output json |
   jq '{Changes: [.ResourceRecordSets[] | select(.Type == "A" or .Type == "AAAA") |
        {Action: "DELETE", ResourceRecordSet: .}]}' > ~/handson/delete-alias.json
   aws route53 change-resource-record-sets --hosted-zone-id "$ZONE_ID" \
     --change-batch file://$HOME/handson/delete-alias.json --query 'ChangeInfo.Status' --output text
   ```

3. Disable the distribution, wait for the change to deploy, then delete it. An enabled distribution cannot be deleted.

   ```bash
   ETAG=$(aws cloudfront get-distribution-config --id "$DIST_ID" --query ETag --output text)
   aws cloudfront get-distribution-config --id "$DIST_ID" --query DistributionConfig --output json |
   jq '.Enabled = false' > ~/handson/dist-off.json
   aws cloudfront update-distribution --id "$DIST_ID" --if-match "$ETAG" \
     --distribution-config file://$HOME/handson/dist-off.json \
     --query 'Distribution.DistributionConfig.Enabled' --output text
   aws cloudfront wait distribution-deployed --id "$DIST_ID" && echo Deployed

   ETAG=$(aws cloudfront get-distribution-config --id "$DIST_ID" --query ETag --output text)
   aws cloudfront delete-distribution --id "$DIST_ID" --if-match "$ETAG" && echo Deleted
   ```

4. Delete the function and the OAC.

   ```bash
   ETAG=$(aws cloudfront describe-function --name index-rewrite --query ETag --output text)
   aws cloudfront delete-function --name index-rewrite --if-match "$ETAG" && echo Function deleted

   ETAG=$(aws cloudfront get-origin-access-control --id "$OAC_ID" --query ETag --output text)
   aws cloudfront delete-origin-access-control --id "$OAC_ID" --if-match "$ETAG" && echo OAC deleted
   ```

5. Delete the certificate and the bucket. `s3 rb --force` deletes everything in the bucket, then the bucket itself.

   ```bash
   aws acm delete-certificate --region us-east-1 --certificate-arn "$CERT_ARN" && echo Certificate deleted
   aws s3 rb "s3://$BUCKET" --force
   ```

6. **Delete the four `aws` NS records in Cloudflare**, then wait for the TTL (300 seconds) to pass.

   If you delete the hosted zone first, the delegation is left behind, and a third party might be able to take over the subdomain. Continue only when this command returns nothing.

   ```bash
   curl -s "https://dns.google/resolve?name=$DOMAIN&type=NS" | jq -r '.Answer[]?.data'
   ```

7. Delete the remaining validation CNAME and the hosted zone. The zone cannot be deleted while it has records other than NS and SOA.

   ```bash
   aws route53 list-resource-record-sets --hosted-zone-id "$ZONE_ID" --output json |
   jq '{Changes: [.ResourceRecordSets[] | select(.Type != "NS" and .Type != "SOA") |
        {Action: "DELETE", ResourceRecordSet: .}]}' > ~/handson/delete-rest.json
   aws route53 change-resource-record-sets --hosted-zone-id "$ZONE_ID" \
     --change-batch file://$HOME/handson/delete-rest.json --query 'ChangeInfo.Status' --output text
   aws route53 delete-hosted-zone --id "$ZONE_ID" --query 'ChangeInfo.Status' --output text
   ```

**Check:** Every command returns nothing, or `None`.

```bash
aws cloudfront list-distributions --query "DistributionList.Items[?Id=='$DIST_ID'].Id" --output text
aws s3api list-buckets --query "Buckets[?Name=='$BUCKET'].Name" --output text
aws acm list-certificates --region us-east-1 --query "CertificateSummaryList[?DomainName=='$DOMAIN'].DomainName" --output text
aws route53 list-hosted-zones-by-name --dns-name "$DOMAIN" --query "HostedZones[?Name=='$DOMAIN.'].Name" --output text
```

Once everything is gone, you can also remove the working files in CloudShell with `rm -r ~/handson ~/aws-astro-static-site`.

References: [Route 53: Deleting a public hosted zone](https://docs.aws.amazon.com/Route53/latest/DeveloperGuide/DeleteHostedZone.html) / [CloudFront: Delete a distribution](https://docs.aws.amazon.com/AmazonCloudFront/latest/DeveloperGuide/HowToDeleteDistribution.html)

## Run log

This section contains measured values only.

| Date | Step | Time taken | Problem and fix |
|---|---|---|---|
| 2027-01-02 | 2 | Within 2 minutes from adding the CNAME to issuance | **The ACM console could not open us-east-1.** It said the Region was not available and suggested activating advanced features. The cause was the project-type account, which is fixed to Sydney. The published policies do not deny ACM actions in us-east-1, so the certificate was requested with the CLI from CloudShell instead, and it was issued |
| 2027-01-02 | 6 | — | **`/about/` returned 403.** S3 has no object named `about/`, and the default root object applies only to `/`. Rewriting the URL to `/about/index.html` with CloudFront Functions made it return 200 |
| 2027-01-02 | 6 | — | **The function doubled part of the URL.** It appended a string containing `about` to `/about`, because it was not clear that `+=` adds to the end. The fix was to append only the missing part. The function was tested with `test-function` before publishing, so the site was not affected |
| 2027-01-02 | 1 to 6 | About 2 hours 20 minutes | Elapsed time from the start of preparation until all three URLs returned 200. Includes waiting, and preparing the guide and the site |
| 2027-01-02 | Lap 2 | Test 1: 24 seconds from deletion to down, 43 seconds for `apply`, 2 minutes 48 seconds from the end of `apply` to recovery | Deleted the A and AAAA alias records with the CLI to take the site down, then restored it with `terraform apply`. Details are in the [lap 2 record](terraform.en.md) |
| 2027-01-02 | Lap 2 | Test 2: 4 minutes 41 seconds to destroy 11 resources, 4 minutes 14 seconds to create them, 4 minutes 57 seconds from the start of creation to 200 | Destroyed everything and rebuilt it with Terraform. The CloudFront distribution takes most of the time (3m17s to destroy, 2m50s to create) |
| 2027-01-02 | Cleanup | 4 minutes 28 seconds to destroy 11 resources | **The bucket for the state file could not be deleted right away.** Versioning was enabled, and 37 versions and 21 delete markers were left. The bucket was deleted after deleting all of them. The NS records in Cloudflare were deleted first, then the hosted zone, and a count across the whole account confirmed that nothing was left |
