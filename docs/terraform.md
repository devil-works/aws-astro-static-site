日本語 | [English](terraform.en.md)

# 2周目の記録: Terraformに取り込み、止めて戻し、作り直し、片付ける

1周目の[手順書](hands-on.md)でCLIから作った構成を、`infra/` のTerraformで管理し直し（IaC化）、そのコードで本当に戻せるかを実際のAWSで確かめた記録です。

1. **IaC化:** 動いているリソースを、作り直さずにTerraformへ取り込む
2. **検証1:** サイトをわざと止めて、Terraformで戻す
3. **検証2:** 構成を全部消して、Terraformで作り直す
4. **片付け:** 課金が残らないように、すべて削除する

> **この記録の状態（2027-01-02時点）**
> 4つとも2027-01-02に実施しました。**サイトは停止済みで、AWS側のリソースは残っていません。** コマンドは実際に実行したものです。時刻はCloudShellの時計（UTC。日本時間は+9時間）で、数値はターミナルの表示を読み取ったものです。1回ずつの実測なので、目安として見てください。

## 前提

| 項目 | 内容 |
|---|---|
| 管理対象 | `infra/` の11リソース（S3バケットと公開ブロックとポリシー、OAC、CloudFront Functions、ディストリビューション、ACM証明書とその検証、検証用CNAME、AliasのAとAAAA） |
| 管理対象外 | Route 53のホストゾーン。`data` で参照するだけにしている。作り直すとNSが変わり、Cloudflare側の登録もやり直しになるため |
| 状態ファイル | S3バックエンド。バケット名は公開しないので、`terraform init` のときに `-backend-config` で渡す |
| 作業場所 | AWS CloudShell（シドニー）。`~/handson/env.sh` に変数と関数を置く |

`env.sh` には、手順書の変数に加えて次の関数がある。

```bash
tfinit() {
  terraform init -input=false -backend-config="bucket=$TF_STATE_BUCKET"
}
```

状態ファイル用のバケットを作ったときのコマンドは、この記録には書いていない。

---

## IaC化: 動いているリソースをTerraformに取り込む

1周目で作ったリソースを消さずに、Terraformの管理下に入れた。進め方はコミットの履歴に残っている。

| 順 | やったこと | コミット |
|---|---|---|
| 1 | 土台を作る。Terraformとプロバイダーの版を固定し、S3バックエンドと変数を用意 | `9ccd364` |
| 2 | リソースのコードを書く。`cloudfront.tf` は、リソース同士をつなぐ3か所（OACのid、関数のarn、証明書のarn）を空欄にしておき、自分で埋めた | `c11beac`、`b8fc8a6` |
| 3 | `import` ブロックを一時的なファイル（`imports.tf`）に書き、`plan` で差分を見てから `apply` で取り込む | `c11beac` |
| 4 | 取り込みが終わったら `import` ブロックを消し、`plan` が `No changes` になることを確かめる | `b8fc8a6` |
| 5 | 作り直しに備えて、証明書の発行待ち、依存の順序、`force_destroy` を足す | `b8fc8a6` |

`import` ブロックの例。IDの形はリソースごとに違う。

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

取り込みのときにターミナルに残っていた出力。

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

- 取り込みでは、リソースは作り直されない。`0 to add`、`0 to destroy` であることを `plan` で確かめてから進めた。サイトは200のままだった。
- `1 to change` は、関数の `publish` だけ。コードと実物の差が、`plan` で1行ずつ見える。

そのあと、表の5のコードを反映した。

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

**取り込んだコードが正しいかは、`No changes` だけではわからない。** 同じコードで一から作れるかは別の話なので、次の2つの検証で確かめた。

## 検証で使う関数

2つの検証で使う関数。`tf` は、アカウントIDやARNを画面に出さないように、applyの出力を絞る。

```bash
tf() { terraform apply -no-color "$1" 2>&1 | tee -a /tmp/tf.log | sed -u 's/ \[id=.*//' | grep --line-buffered -E 'complete after|complete!|Error'; }
auth() { aws route53 test-dns-answer --hosted-zone-id "${ZONE_ID##*/}" --record-name "$DOMAIN" --record-type A --query 'length(RecordData || `[]`)' --output text; }
web() { curl -s -m 5 -o /dev/null -w '%{http_code}' "https://$DOMAIN$1"; }
```

- `auth`: Route 53の権威サーバーが返すAレコードの件数。0なら、レコードがない。
- `web`: サイトのHTTPステータス。`000` は、つながらなかったことを表す。

どの検証でも、消す前に `plan` をファイルに保存し、対象を目で確かめてから、そのファイルを `apply` した。`-auto-approve` は使っていない。

---

## 検証1: サイトをわざと止めて、Terraformで戻す

AliasのAとAAAAをCLIで直接消し、Terraformの管理から外れた変更（ドリフト）を作る。`terraform plan` が差分に気づき、`apply` で戻せることを確かめる。

### 止める

```bash
# 消す対象をファイルに書き出して、確かめる
aws route53 list-resource-record-sets --hosted-zone-id "$ZONE_ID" --output json | jq --arg n "$DOMAIN." '{Changes: [.ResourceRecordSets[] | select(.Name == $n and (.Type == "A" or .Type == "AAAA")) | {Action: "DELETE", ResourceRecordSet: .}]}' > /tmp/del.json; jq -r '.Changes[] | .Action + " " + .ResourceRecordSet.Name + " " + .ResourceRecordSet.Type' /tmp/del.json

# 消す
aws route53 change-resource-record-sets --hosted-zone-id "$ZONE_ID" --change-batch file:///tmp/del.json --query ChangeInfo.Status --output text; date +%T

# 止まるまで10秒ごとに見る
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

### 戻す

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
（10秒ごとに同じ行が続く）
19:52:13 Route53=4 site=200
No changes. Your infrastructure matches the configuration.
```

### 結果

| 区間 | 時間 |
|---|---|
| 削除から、サイトが止まるまで | 24秒（19:46:46 → 19:47:10） |
| `apply` の所要時間 | 43秒（19:48:42 → 19:49:25） |
| `apply` の終了から、サイトが戻るまで | 2分48秒（19:49:25 → 19:52:13） |
| サイトが止まっていた時間 | 5分03秒（19:47:10 → 19:52:13） |

- `plan` は、消えた2件だけを「作る」と正しく出した。
- Route 53の応答は、`apply` が終わった直後の確認（19:49:56）で戻っていた。それでもCloudShellからは、さらに2分あまりつながらなかった。原因は確かめていない。止まっている間に引いた「レコードがない」という結果が、名前解決の途中でキャッシュされていた可能性がある。
- **レコードを戻した時刻と、利用者から見て戻る時刻は同じではない。** 復旧時間を言うときは、後者で測る必要がある。

---

## 検証2: 構成を全部消して、Terraformで作り直す

### 消す

```bash
terraform plan -destroy -no-color -out=/tmp/destroy.tfplan > /tmp/destroy.txt 2>&1; grep -E 'will be|must be|Plan:|No changes|Error' /tmp/destroy.txt
aws s3 ls "s3://$BUCKET" --recursive | awk '{print $4}'
date +%T
tf /tmp/destroy.tfplan; date +%T
```

`plan` が「11 to destroy」で、ホストゾーン（`aws_route53_zone`）を含まないことを確かめてから進めた。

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

消えたことの確認。

```bash
echo "管理中: $(terraform state list | grep -vc '^data\.')"; echo "CloudFront: $(aws cloudfront list-distributions --query "length(DistributionList.Items[?Aliases.Items[0]=='$DOMAIN'] || \`[]\`)" --output text)"; aws s3api head-bucket --bucket "$BUCKET" > /dev/null 2>&1 && echo "バケット: あり" || echo "バケット: なし"; echo "ホストゾーン: $(aws route53 get-hosted-zone --id "$ZONE_ID" --query HostedZone.Name --output text)"
```

```text
20:35:21 Route53=0 site=000
管理中: 0
CloudFront: 0
バケット: なし
ホストゾーン: aws.devil-code.com.
```

### 作り直す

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

動作の確認。上の3つが200、S3への直接アクセスが403なら、元と同じ状態に戻っている。

```bash
for p in / /about/ /about; do echo "$(web $p) $p"; done; echo "$(curl -s -o /dev/null -w '%{http_code}' "https://$BUCKET.s3.$AWS_REGION.amazonaws.com/index.html") S3直接"
terraform plan -no-color | grep -E 'Plan:|No changes|Error'
```

```text
200 /
200 /about/
200 /about
403 S3直接
No changes. Your infrastructure matches the configuration.
```

作り直すと、ディストリビューション、OAC、証明書のIDが変わる。`env.sh` に保存していた値は、取り直して保存し直した。

### 結果

| 区間 | 時間 |
|---|---|
| 11件の削除 | 4分41秒（20:30:09 → 20:34:50） |
| 11件の作成 | 4分14秒（20:44:46 → 20:49:00） |
| 作成の開始から、サイトが200を返すまで | 4分57秒（20:44:46 → 20:49:43） |

- 時間のほとんどは、CloudFrontのディストリビューションが占める（削除3分17秒、作成2分50秒）。Route 53のレコードは、1件あたり32秒かかった。
- 証明書は、作成の開始から約45秒で発行まで進んだ（証明書9秒、検証用CNAME32秒、発行待ち2秒）。`aws_acm_certificate_validation` と `depends_on` で、発行前の証明書がCloudFrontに渡らないようにしている。
- S3バケットはファイルが入ったまま消せた。`force_destroy = true` にしているため。中身はビルドすれば作り直せる。
- ホストゾーンを管理対象から外していたので、NSは変わらず、Cloudflare側は何も触らずに済んだ。

---

## 片付け

検証のあと、次の順に消した。**削除は元に戻せない。**

| 順 | 対象 | 方法 |
|---|---|---|
| 1 | Terraformが管理する11件 | `terraform plan -destroy` を保存して `apply` |
| 2 | Cloudflareの `aws` のNSレコード4件 | Cloudflareの画面で削除 |
| 3 | Route 53のホストゾーン | CLI |
| 4 | 状態ファイル用のS3バケット | CLI。全バージョンを消してから |

### 1. Terraformが管理する11件

```bash
source ~/handson/env.sh; cd ~/aws-astro-static-site/infra && tfinit | grep -E 'successfully initialized|Error'; terraform plan -destroy -no-color -out=/tmp/cleanup.tfplan > /tmp/cleanup.txt 2>&1; grep -E 'will be|must be|Plan:|No changes|Error' /tmp/cleanup.txt
date +%T; terraform apply -no-color /tmp/cleanup.tfplan 2>&1 | sed -u 's/ \[id=.*//' | grep --line-buffered -E 'complete after|complete!|Error'; date +%T
```

```text
Plan: 0 to add, 0 to change, 11 to destroy.
21:44:31
（11件の Destruction complete。ディストリビューションは3分18秒）
Apply complete! Resources: 0 added, 0 changed, 11 destroyed.
21:48:59
```

### 2と3. 委任を外してから、ホストゾーンを消す

ホストゾーンにNSとSOAしか残っていないことを確かめる。

```bash
aws route53 list-resource-record-sets --hosted-zone-id "$ZONE_ID" --query 'ResourceRecordSets[].[Name,Type]' --output text
```

Cloudflareの `devil-code.com` のDNSで、名前が `aws` のNSレコード4件を消す。そのあとでホストゾーンを消す。

```bash
aws route53 delete-hosted-zone --id "$ZONE_ID" --query ChangeInfo.Status --output text
```

ホストゾーンを先に消すと、委任だけが残り、第三者にサブドメインを乗っ取られるおそれがある。

> **手順書と違った点:** [手順書の手順7](hands-on.md)では、NSレコードを消したあとTTL（300秒）が過ぎるのを待つ。今回は待たずに、数分のうちにホストゾーンを消した。キャッシュに委任が残る時間があるので、待つほうが安全。

### 4. 状態ファイル用のバケット

バージョニングが有効なバケットは、`s3 rb --force` では消せない。過去のバージョンと削除マーカーが残るため。今回は、ファイルは1つだけだったが、バージョン37件と削除マーカー21件が残っていた。

```bash
# 件数を見る
echo "versioning=$(aws s3api get-bucket-versioning --bucket "$TF_STATE_BUCKET" --query Status --output text) versions/markers=$(aws s3api list-object-versions --bucket "$TF_STATE_BUCKET" --query '[length(Versions || `[]`), length(DeleteMarkers || `[]`)]' --output text)"

# 全バージョンと削除マーカーを消す
for k in Versions DeleteMarkers; do aws s3api delete-objects --bucket "$TF_STATE_BUCKET" --delete "$(aws s3api list-object-versions --bucket "$TF_STATE_BUCKET" --query "{Objects: $k[].{Key:Key,VersionId:VersionId}, Quiet: \`true\`}" --output json)"; done

# バケットを消す
aws s3api delete-bucket --bucket "$TF_STATE_BUCKET"
```

`delete-objects` は1回で1,000件まで。それより多いときは繰り返す。

### 確認

アカウント全体で数えた。

```bash
echo "CF=$(aws cloudfront list-distributions --query 'length(DistributionList.Items || `[]`)' --output text) Fn=$(aws cloudfront list-functions --query 'length(FunctionList.Items || `[]`)' --output text) OAC=$(aws cloudfront list-origin-access-controls --query 'length(OriginAccessControlList.Items || `[]`)' --output text) ACMuse1=$(aws acm list-certificates --region us-east-1 --query 'length(CertificateSummaryList)' --output text) ACMsyd=$(aws acm list-certificates --query 'length(CertificateSummaryList)' --output text) Zones=$(aws route53 list-hosted-zones --query 'length(HostedZones)' --output text) Buckets=$(aws s3api list-buckets --query 'length(Buckets)' --output text)"
```

```text
CF=0 Fn=0 OAC=0 ACMuse1=0 ACMsyd=0 Zones=0 Buckets=0
```

Cloudflareの `devil-code.com` は、委任の前と同じ9件のレコードに戻った。

確認したのは上の7項目だけ。IAM、ほかのリージョン、ほかのサービスは見ていない。CloudShellのホームディレクトリ（`~/handson`、`~/aws-astro-static-site`）は残している。

もう一度作るときは、状態ファイル用のバケット、ホストゾーン、CloudflareのNS登録からやり直す。ネームサーバーの値は前回と変わる。

## 作業中に起きたこと

| 起きたこと | 対応 |
|---|---|
| CloudShellを別のタブで開くと、新しいシェルになり、定義した関数（`tf` など）と作業ディレクトリが引き継がれなかった | 長い手順は、同じタブで最後まで行う。途中で開き直したら、`env.sh` の読み込みと関数の定義からやり直す |
| `apply` の途中で、ターミナルに `detached` と出て画面が切り替わった | 画面をクリックしてつなぎ直すと、`apply` は動き続けていた。`Ctrl+C` は押さない |
| 止まっているサイトをブラウザで開くと `ERR_NAME_NOT_RESOLVED` になる | 名前解決ができない状態。ホストゾーンにAとAAAAがないため |
