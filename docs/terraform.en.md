[日本語](terraform.md) | English

# Lap 2 record: Import into Terraform, stop and restore, rebuild, clean up

Lap 1 built the setup with the CLI, following the [guide](hands-on.en.md). Lap 2 put that setup under Terraform in `infra/` (infrastructure as code) and checked on real AWS that the code can actually bring it back.

1. **Import:** Bring the running resources into Terraform without recreating them
2. **Test 1:** Take the site down on purpose, then restore it with Terraform
3. **Test 2:** Destroy the whole setup, then rebuild it with Terraform
4. **Cleanup:** Delete everything so that no charges remain

> This is a translation of the [Japanese record](terraform.md). If the two differ, the Japanese version is correct. The Japanese labels that some commands print are translated here.

> **Status of this record (as of 2027-01-02)**
> All four were done on 2027-01-02. **The site is shut down, and no resources remain on AWS.** The commands are the ones that were actually run. Times are from the CloudShell clock (UTC; Japan time is 9 hours ahead), and the numbers were read from the terminal. Each was measured once, so treat them as a rough guide.

## Setup

| Item | Details |
|---|---|
| Managed | The 11 resources in `infra/` (the S3 bucket, its public access block and policy, the OAC, the CloudFront function, the distribution, the ACM certificate and its validation, the validation CNAME, and the A and AAAA alias records) |
| Not managed | The Route 53 hosted zone. It is only read through a `data` source. Recreating it would change the name servers and mean registering them in Cloudflare again |
| State file | S3 backend. The bucket name is not published, so it is passed with `-backend-config` at `terraform init` |
| Where the work happens | AWS CloudShell (Sydney). Variables and functions live in `~/handson/env.sh` |

In addition to the variables from the guide, `env.sh` has this function.

```bash
tfinit() {
  terraform init -input=false -backend-config="bucket=$TF_STATE_BUCKET"
}
```

The commands that created the state bucket are not in this record.

---

## Import: Bring the running resources into Terraform

The resources from lap 1 were put under Terraform without deleting them. The commit history shows how.

| Order | What was done | Commit |
|---|---|---|
| 1 | Lay the base: pin the Terraform and provider versions, and set up the S3 backend and the variables | `9ccd364` |
| 2 | Write the resource code. In `cloudfront.tf`, the three places that connect resources (the OAC id, the function ARN, the certificate ARN) were left blank and filled in by hand | `c11beac`, `b8fc8a6` |
| 3 | Write `import` blocks in a temporary file (`imports.tf`), read the diff in `plan`, then import with `apply` | `c11beac` |
| 4 | After the import, delete the `import` blocks and check that `plan` reports `No changes` | `b8fc8a6` |
| 5 | Prepare for a rebuild: wait for the certificate to be issued, set the dependency order, and add `force_destroy` | `b8fc8a6` |

Examples of `import` blocks. The format of the ID differs for each resource type.

```hcl
import {
  to = aws_cloudfront_distribution.site
  id = var.dist_id
}

import {
  for_each = toset(["A", "AAAA"])
  to       = aws_route53_record.alias[each.key]
  id       = "${data.aws_route53_zone.site.zone_id}_${var.domain}_${each.key}"
}
```

Output that was left in the terminal from the import.

```text
Plan: 8 to import, 0 to add, 1 to change, 0 to destroy.
  ~ update in-place
  ~ resource "aws_cloudfront_function" "index_rewrite" {
      + publish = true
Apply complete! Resources: 8 imported, 0 added, 1 changed, 0 destroyed.
No changes. Your infrastructure matches the configuration.
200 /
200 /about/
200 /about
```

- An import does not recreate resources. `plan` showed `0 to add` and `0 to destroy` before going ahead, and the site kept returning 200.
- The `1 to change` was only `publish` on the function. `plan` shows each difference between the code and the real resource, line by line.

After that, the code from row 5 was applied.

```bash
terraform plan -no-color -out=/tmp/prep.tfplan > /tmp/prep.txt 2>&1; grep -E 'will be|must be|Plan:|No changes|Error' /tmp/prep.txt
terraform apply -no-color /tmp/prep.tfplan | tail -1
```

```text
  # aws_acm_certificate_validation.site will be created
  # aws_cloudfront_function.index_rewrite will be updated in-place
  # aws_s3_bucket.site will be updated in-place
Plan: 1 to add, 2 to change, 0 to destroy.
Apply complete! Resources: 1 added, 2 changed, 0 destroyed.
No changes. Your infrastructure matches the configuration.
```

**`No changes` alone does not prove that the imported code is right.** Whether the same code can build everything from nothing is a separate question, so the next two tests checked it.

## Functions used in the tests

The two tests use these functions. `tf` filters the output of `apply` so that the account ID and ARNs do not appear on screen.

```bash
tf() { terraform apply -no-color "$1" 2>&1 | tee -a /tmp/tf.log | sed -u 's/ \[id=.*//' | grep --line-buffered -E 'complete after|complete!|Error'; }
auth() { aws route53 test-dns-answer --hosted-zone-id "${ZONE_ID##*/}" --record-name "$DOMAIN" --record-type A --query 'length(RecordData || `[]`)' --output text; }
web() { curl -s -m 5 -o /dev/null -w '%{http_code}' "https://$DOMAIN$1"; }
```

- `auth`: the number of A records that the Route 53 authoritative servers return. 0 means there is no record.
- `web`: the HTTP status of the site. `000` means the connection failed.

In every test, `plan` was saved to a file before deleting anything, the targets were checked by eye, and then that file was applied. `-auto-approve` was not used.

---

## Test 1: Take the site down on purpose, then restore it with Terraform

Delete the A and AAAA alias records directly with the CLI. This creates a change outside Terraform (drift). Check that `terraform plan` notices the difference and that `apply` restores it.

### Take it down

```bash
# Write the records to delete to a file and check them
aws route53 list-resource-record-sets --hosted-zone-id "$ZONE_ID" --output json | jq --arg n "$DOMAIN." '{Changes: [.ResourceRecordSets[] | select(.Name == $n and (.Type == "A" or .Type == "AAAA")) | {Action: "DELETE", ResourceRecordSet: .}]}' > /tmp/del.json; jq -r '.Changes[] | .Action + " " + .ResourceRecordSet.Name + " " + .ResourceRecordSet.Type' /tmp/del.json

# Delete
aws route53 change-resource-record-sets --hosted-zone-id "$ZONE_ID" --change-batch file:///tmp/del.json --query ChangeInfo.Status --output text; date +%T

# Check every 10 seconds until the site is down
for i in $(seq 30); do a=$(auth); w=$(web); echo "$(date +%T) Route53=$a site=$w"; [ "$a" = 0 ] && [ "$w" = 000 ] && break; sleep 10; done
```

```text
DELETE aws.devil-code.com. A
DELETE aws.devil-code.com. AAAA
PENDING
19:46:46
19:46:58 Route53=0 site=200
19:47:10 Route53=0 site=000
```

### Restore

```bash
terraform plan -no-color -out=/tmp/fix.tfplan > /tmp/fix.txt 2>&1; grep -E 'will be|must be|Plan:|No changes|Error' /tmp/fix.txt
date +%T; terraform apply -no-color /tmp/fix.tfplan | tail -1; date +%T
for i in $(seq 80); do a=$(auth); w=$(web); echo "$(date +%T) Route53=$a site=$w"; [ "$a" != 0 ] && [ "$w" = 200 ] && break; sleep 10; done
terraform plan -no-color | grep -E 'Plan:|No changes|Error'
```

```text
  # aws_route53_record.alias["A"] will be created
  # aws_route53_record.alias["AAAA"] will be created
Plan: 2 to add, 0 to change, 0 to destroy.
19:48:42
Apply complete! Resources: 2 added, 0 changed, 0 destroyed.
19:49:25
19:49:56 Route53=4 site=000
(the same line repeats every 10 seconds)
19:52:13 Route53=4 site=200
No changes. Your infrastructure matches the configuration.
```

### Results

| Interval | Time |
|---|---|
| From the deletion until the site went down | 24 seconds (19:46:46 → 19:47:10) |
| Time taken by `apply` | 43 seconds (19:48:42 → 19:49:25) |
| From the end of `apply` until the site was back | 2 minutes 48 seconds (19:49:25 → 19:52:13) |
| Time the site was down | 5 minutes 3 seconds (19:47:10 → 19:52:13) |

- `plan` correctly listed only the two deleted records as "to be created".
- Route 53 was already answering at the first check after `apply` finished (19:49:56). Even so, CloudShell could not connect for a little over two more minutes. The cause was not checked. The "no such record" result looked up while the site was down may have been cached somewhere along the resolution path.
- **The time when the records are restored is not the time when the site is back for a visitor.** Recovery time has to be measured at the second one.

---

## Test 2: Destroy the whole setup, then rebuild it with Terraform

### Destroy

```bash
terraform plan -destroy -no-color -out=/tmp/destroy.tfplan > /tmp/destroy.txt 2>&1; grep -E 'will be|must be|Plan:|No changes|Error' /tmp/destroy.txt
aws s3 ls "s3://$BUCKET" --recursive | awk '{print $4}'
date +%T
tf /tmp/destroy.tfplan; date +%T
```

Before going ahead, `plan` showed "11 to destroy" and did not include the hosted zone (`aws_route53_zone`).

```text
20:30:09
aws_s3_bucket_policy.site: Destruction complete after 0s
aws_s3_bucket_public_access_block.site: Destruction complete after 1s
aws_route53_record.alias["AAAA"]: Destruction complete after 32s
aws_route53_record.alias["A"]: Destruction complete after 32s
aws_cloudfront_distribution.site: Destruction complete after 3m17s
aws_acm_certificate_validation.site: Destruction complete after 0s
aws_cloudfront_origin_access_control.site: Destruction complete after 0s
aws_s3_bucket.site: Destruction complete after 0s
aws_cloudfront_function.index_rewrite: Destruction complete after 2s
aws_route53_record.cert_validation: Destruction complete after 32s
aws_acm_certificate.site: Destruction complete after 0s
Apply complete! Resources: 0 added, 0 changed, 11 destroyed.
20:34:50
```

Check that everything is gone.

```bash
echo "Managed: $(terraform state list | grep -vc '^data\.')"; echo "CloudFront: $(aws cloudfront list-distributions --query "length(DistributionList.Items[?Aliases.Items[0]=='$DOMAIN'] || \`[]\`)" --output text)"; aws s3api head-bucket --bucket "$BUCKET" > /dev/null 2>&1 && echo "Bucket: yes" || echo "Bucket: none"; echo "Hosted zone: $(aws route53 get-hosted-zone --id "$ZONE_ID" --query HostedZone.Name --output text)"
```

```text
20:35:21 Route53=0 site=000
Managed: 0
CloudFront: 0
Bucket: none
Hosted zone: aws.devil-code.com.
```

### Rebuild

```bash
terraform plan -no-color -out=/tmp/rebuild.tfplan > /tmp/rebuild.txt 2>&1; grep -E 'Plan:|No changes|Error' /tmp/rebuild.txt
date +%T; tf /tmp/rebuild.tfplan; date +%T
aws s3 sync ../dist/ "s3://$BUCKET/" --delete | wc -l; date +%T
for i in $(seq 80); do a=$(auth); w=$(web /); echo "$(date +%T) Route53=$a site=$w"; [ "$a" != 0 ] && [ "$w" = 200 ] && break; sleep 10; done
```

```text
Plan: 11 to add, 0 to change, 0 to destroy.
20:44:46
aws_s3_bucket.site: Creation complete after 1s
aws_s3_bucket_public_access_block.site: Creation complete after 0s
aws_cloudfront_origin_access_control.site: Creation complete after 2s
aws_cloudfront_function.index_rewrite: Creation complete after 4s
aws_acm_certificate.site: Creation complete after 9s
aws_route53_record.cert_validation: Creation complete after 32s
aws_acm_certificate_validation.site: Creation complete after 2s
aws_cloudfront_distribution.site: Creation complete after 2m50s
aws_s3_bucket_policy.site: Creation complete after 0s
aws_route53_record.alias["AAAA"]: Creation complete after 32s
aws_route53_record.alias["A"]: Creation complete after 32s
Apply complete! Resources: 11 added, 0 changed, 0 destroyed.
20:49:00
4
20:49:26
20:49:43 Route53=4 site=200
```

Check that it works. If the first three return 200 and direct access to S3 returns 403, the setup is back to what it was.

```bash
for p in / /about/ /about; do echo "$(web $p) $p"; done; echo "$(curl -s -o /dev/null -w '%{http_code}' "https://$BUCKET.s3.$AWS_REGION.amazonaws.com/index.html") S3 direct"
terraform plan -no-color | grep -E 'Plan:|No changes|Error'
```

```text
200 /
200 /about/
200 /about
403 S3 direct
No changes. Your infrastructure matches the configuration.
```

A rebuild changes the IDs of the distribution, the OAC, and the certificate. The values saved in `env.sh` were fetched and saved again.

### Results

| Interval | Time |
|---|---|
| Destroying 11 resources | 4 minutes 41 seconds (20:30:09 → 20:34:50) |
| Creating 11 resources | 4 minutes 14 seconds (20:44:46 → 20:49:00) |
| From the start of creation until the site returned 200 | 4 minutes 57 seconds (20:44:46 → 20:49:43) |

- The CloudFront distribution takes most of the time (3m17s to destroy, 2m50s to create). Each Route 53 record took 32 seconds.
- The certificate was issued about 45 seconds after creation started (certificate 9s, validation CNAME 32s, waiting for issuance 2s). `aws_acm_certificate_validation` and `depends_on` keep an unissued certificate from being passed to CloudFront.
- The S3 bucket was deleted with its files still in it, because `force_destroy = true` is set. The files can be rebuilt from the source.
- The hosted zone was kept out of Terraform, so the name servers did not change and nothing had to be touched in Cloudflare.

---

## Cleanup

After the tests, everything was deleted in this order. **Deletion cannot be undone.**

| Order | Target | How |
|---|---|---|
| 1 | The 11 resources that Terraform manages | Save `terraform plan -destroy`, then `apply` it |
| 2 | The four `aws` NS records in Cloudflare | Delete them in the Cloudflare dashboard |
| 3 | The Route 53 hosted zone | CLI |
| 4 | The S3 bucket for the state file | CLI, after deleting every version |

### 1. The 11 resources that Terraform manages

```bash
source ~/handson/env.sh; cd ~/aws-astro-static-site/infra && tfinit | grep -E 'successfully initialized|Error'; terraform plan -destroy -no-color -out=/tmp/cleanup.tfplan > /tmp/cleanup.txt 2>&1; grep -E 'will be|must be|Plan:|No changes|Error' /tmp/cleanup.txt
date +%T; terraform apply -no-color /tmp/cleanup.tfplan 2>&1 | sed -u 's/ \[id=.*//' | grep --line-buffered -E 'complete after|complete!|Error'; date +%T
```

```text
Plan: 0 to add, 0 to change, 11 to destroy.
21:44:31
(11 "Destruction complete" lines; the distribution took 3m18s)
Apply complete! Resources: 0 added, 0 changed, 11 destroyed.
21:48:59
```

### 2 and 3. Remove the delegation, then delete the hosted zone

Check that only the NS and SOA records are left in the hosted zone.

```bash
aws route53 list-resource-record-sets --hosted-zone-id "$ZONE_ID" --query 'ResourceRecordSets[].[Name,Type]' --output text
```

In the Cloudflare DNS for `devil-code.com`, delete the four NS records named `aws`. Then delete the hosted zone.

```bash
aws route53 delete-hosted-zone --id "$ZONE_ID" --query ChangeInfo.Status --output text
```

If the hosted zone is deleted first, only the delegation remains, and a third party could take over the subdomain.

> **Where this differed from the guide:** [Step 7 of the guide](hands-on.en.md) waits for the TTL (300 seconds) to pass after deleting the NS records. This time the hosted zone was deleted within a few minutes, without waiting. The delegation can stay in caches for a while, so waiting is safer.

### 4. The bucket for the state file

A bucket with versioning enabled cannot be deleted with `s3 rb --force`, because old versions and delete markers remain. This bucket held only one file, but 37 versions and 21 delete markers were left.

```bash
# Count them
echo "versioning=$(aws s3api get-bucket-versioning --bucket "$TF_STATE_BUCKET" --query Status --output text) versions/markers=$(aws s3api list-object-versions --bucket "$TF_STATE_BUCKET" --query '[length(Versions || `[]`), length(DeleteMarkers || `[]`)]' --output text)"

# Delete every version and delete marker
for k in Versions DeleteMarkers; do aws s3api delete-objects --bucket "$TF_STATE_BUCKET" --delete "$(aws s3api list-object-versions --bucket "$TF_STATE_BUCKET" --query "{Objects: $k[].{Key:Key,VersionId:VersionId}, Quiet: \`true\`}" --output json)"; done

# Delete the bucket
aws s3api delete-bucket --bucket "$TF_STATE_BUCKET"
```

`delete-objects` handles up to 1,000 objects per call. Repeat it if there are more.

### Check

Counted across the whole account.

```bash
echo "CF=$(aws cloudfront list-distributions --query 'length(DistributionList.Items || `[]`)' --output text) Fn=$(aws cloudfront list-functions --query 'length(FunctionList.Items || `[]`)' --output text) OAC=$(aws cloudfront list-origin-access-controls --query 'length(OriginAccessControlList.Items || `[]`)' --output text) ACMuse1=$(aws acm list-certificates --region us-east-1 --query 'length(CertificateSummaryList)' --output text) ACMsyd=$(aws acm list-certificates --query 'length(CertificateSummaryList)' --output text) Zones=$(aws route53 list-hosted-zones --query 'length(HostedZones)' --output text) Buckets=$(aws s3api list-buckets --query 'length(Buckets)' --output text)"
```

```text
CF=0 Fn=0 OAC=0 ACMuse1=0 ACMsyd=0 Zones=0 Buckets=0
```

The Cloudflare DNS for `devil-code.com` is back to the same 9 records as before the delegation.

Only the seven items above were checked. IAM, other Regions, and other services were not. The CloudShell home directory (`~/handson`, `~/aws-astro-static-site`) was left in place.

To build the site again, start over from the state bucket, the hosted zone, and the NS records in Cloudflare. The name servers will be different from last time.

## What happened during the work

| What happened | What to do |
|---|---|
| Opening CloudShell in another tab started a new shell. The functions defined earlier (`tf` and the others) and the working directory were not carried over | Run a long procedure in the same tab to the end. After reopening, start again from loading `env.sh` and defining the functions |
| In the middle of `apply`, the terminal showed `detached` and the screen changed | Clicking the terminal reconnected it, and `apply` was still running. Do not press `Ctrl+C` |
| Opening the stopped site in a browser gives `ERR_NAME_NOT_RESOLVED` | The name cannot be resolved, because the hosted zone has no A or AAAA record |
