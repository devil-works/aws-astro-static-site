日本語 | [English](hands-on.en.md)

# 手順書: Astro静的サイトをAWSで公開する（1周目・CLI）

`https://aws.devil-code.com` で、AstroのサイトをS3 + CloudFront + ACM + Route 53から公開する手順です。

> **この手順書の状態（2027-01-02時点）**
> 手順0〜6は実施済みで、2027-01-02に `aws.devil-code.com` での公開を確認しました。**サイトは2027-01-02に停止し、AWS側のリソースはすべて削除しました。** 公開できていたときの画面と結果は、手順6に残しています。手順7（片付け）のコマンドは**実際のAWSでは未実施**です（AWSの模擬環境（moto）で試しただけ）。実際の片付けは、2周目のTerraformで行いました。→ [2周目の記録](terraform.md)

## 作業する場所

手元のパソコンにリポジトリは置かない。GitHubにあるものを正とする。

| 手順 | 場所 |
|---|---|
| 1 | AWSコンソールとCloudflareの画面 |
| 2〜7 | AWS CloudShell（コンソール内のターミナル）。3はコンソールでもできる。7ではCloudflareの画面も使う |

## アカウントの前提（プロジェクト型）

このハンズオンは、新しいサインアップで作られる「プロジェクト」型のAWSアカウントで行う。従来型のアカウントとは次の点が違う。

| 違い | この手順での対応 |
|---|---|
| リージョンが1つに固定される。このアカウントは**シドニー（ap-southeast-2）** | S3とCloudShellはシドニーを使う |
| ACMのコンソールで us-east-1 を開けない | 証明書はCloudShellからCLIで発行する（手順2） |
| CloudFrontでAWS WAFを使えない | WAFは無効にする。WAFが必須の定額プランも選ばず、従量課金にする（手順4） |
| エクスポート可能な証明書を発行できない | 今回は使わないので影響なし |

CloudFrontとRoute 53はグローバルサービスなので、コンソールからそのまま使える。

> **「高度な機能をアクティブ化する」は押さない。** 一度有効にすると元に戻せず、支出上限も使えなくなる。

参考: [プロジェクトのリージョン](https://docs.aws.amazon.com/accounts/latest/reference/project-regions.html) / [プロジェクトに適用されるポリシー](https://docs.aws.amazon.com/accounts/latest/reference/scps-and-rcps-for-projects.html) / [高度な機能の有効化](https://docs.aws.amazon.com/accounts/latest/reference/activate-advanced-features.html)

## 進み具合

| 手順 | 内容 | 料金 | 状態 |
|---|---|---|---|
| 0 | Astroサイトを作る | — | 実施済み（2027-01-02） |
| 1 | Route 53のホストゾーンと委任 | **【有料】** | 実施済み（2027-01-02） |
| 2 | ACM証明書 | 【無料】 | 実施済み（2027-01-02） |
| 3 | S3バケット | **【有料】** | 実施済み（2027-01-02） |
| 4 | CloudFront + OAC | 【無料枠あり】 | 実施済み（2027-01-02） |
| 5 | Route 53のAlias | 【無料】 | 実施済み（2027-01-02） |
| 6 | ビルドと配信、403の再現と修正 | **【有料】** | 実施済み（2027-01-02） |
| 7 | 片付け | — | この手順のコマンドは未実施。片付けはTerraformで実施済み（2027-01-02、[2周目の記録](terraform.md)） |

## 構成

![構成図。閲覧者はCloudflare DNSで名前解決し、委任先のRoute 53のAliasからCloudFrontにHTTPSで接続する。CloudFrontはus-east-1のACM証明書とCloudFront Functionsを使い、シドニーの非公開S3バケットをOACの署名付きリクエストで読む](images/architecture.ja.png)

*AWS公式のアーキテクチャアイコン（2026年7月31日版）を使用。編集用のSVG: [architecture.ja.svg](images/architecture.ja.svg)*

## 費用の目安（2027-01-02に公式情報を確認）

料金の表記は3種類。

- **【有料】** 使い始めた時点から課金される
- **【無料枠あり】** 枠の中なら無料。超えた分は課金される
- **【無料】** この手順での使い方なら課金されない

| 表記 | サービス | 費用 | 手順 |
|---|---|---|---|
| **【有料】** | Route 53 ホストゾーン | 月0.50ドル。日割りなし。作成から12時間以内に削除すれば無料（クエリ分は別） | 1 |
| **【有料】** | Route 53 クエリ | 100万件あたり0.40ドル。CloudFront宛てのAliasは無料 | 1、5 |
| **【有料】** | S3（シドニーリージョン） | 保存は1GBあたり月0.025ドル。PUTなどは1,000件あたり0.0055ドル、GETなどは1万件あたり0.0044ドル | 3、6 |
| 【無料枠あり】 | CloudFront（従量課金） | 月1TB、1,000万リクエストまで無料 | 4 |
| 【無料枠あり】 | CloudFront Functions | 月200万回の実行まで無料。超過分は100万回あたり0.10ドル | 6 |
| 【無料枠あり】 | CloudFront invalidation | 月1,000パスまで無料。`/*` は1パスと数える | 6 |
| 【無料】 | ACM証明書 | CloudFrontで使うものは無料 | 2 |
| 【無料】 | CloudShell | 本体は無料。S3などの利用分は別 | 2〜7 |

このサイトは数ファイルだけなので、S3の費用はごくわずか。主な費用はホストゾーンの月0.50ドルになる。無料枠のクレジットがあるアカウントでも、表記はクレジットを使う前の料金で付けている。

出典: [Route 53](https://aws.amazon.com/route53/pricing/) / [ACM](https://aws.amazon.com/certificate-manager/pricing/) / [CloudFront](https://aws.amazon.com/cloudfront/faqs/) / [invalidation](https://docs.aws.amazon.com/AmazonCloudFront/latest/DeveloperGuide/PayingForInvalidation.html) / [CloudShell](https://aws.amazon.com/cloudshell/pricing/) / S3とCloudFront Functionsは[AWS Price List](https://docs.aws.amazon.com/awsaccountbilling/latest/aboutv2/using-the-aws-price-list-bulk-api.html)の公開データ

## 公開リポジトリでの注意

- アクセスキー、パスワード、AWSアカウントID（12桁）、それを含むARNは書かない。
- バケット名やディストリビューションIDなどの実際の値は、CloudShellの `~/handson/env.sh` に置く。リポジトリには入れない。
- push前に `git status` と `git diff --cached` で中身を見る。

---

## 手順0: Astroサイトを作る（実施済み）

Astroの公式 `minimal` 雛形をもとに、2ページだけのサイトを用意した。

| ファイル | 役割 |
|---|---|
| `src/pages/index.astro` | トップ（Hello World） |
| `src/pages/about.astro` | `/about/`。手順6で403を再現するためのページ |
| `astro.config.mjs` | `site` に公開先のURLを設定 |
| `.nvmrc` | 使うNode.jsの版（24系） |

**完了条件:** `npm run build` で `dist/index.html` と `dist/about/index.html` ができる。→ 確認済み

## 準備: CloudShellで変数を用意する【無料】

コンソールの右上のリージョンがシドニーになっていることを確かめ、上部のアイコンからCloudShellを開く。コンソールのサインインを引き継ぐので、アクセスキーは作らない。

最初の1回だけ実行する。

```bash
mkdir -p ~/handson
cat > ~/handson/env.sh <<'EOS'
export AWS_PAGER=""
export AWS_REGION=ap-southeast-2
DOMAIN=aws.devil-code.com
save() {
  case "${!1}" in
    ""|None) echo "$1 を取得できていません" ;;
    *) echo "$1='${!1}'" >> ~/handson/env.sh ;;
  esac
}
EOS
source ~/handson/env.sh
```

- `AWS_PAGER=""`: 長い出力で画面が止まらないようにする。
- `AWS_REGION`: 何も指定しないコマンドの対象をシドニーにする。
- `save 変数名`: 作ったもののIDを `env.sh` に書き足す。空なら知らせる。

**CloudShellを開き直したら、まずこれを実行する。** 保存したIDがすべて戻る。

```bash
source ~/handson/env.sh
```

> `env.sh` にはアカウントIDを含むARNが入る。リポジトリの外（`~/handson`）に置き、中身を画面で共有しない。手順のコマンドは、アカウントIDを表示しないように出力を絞っている。

「作る」コマンドは1回だけ実行する。2回実行すると、同じものが2つできるか、エラーになる。

## 手順1: Route 53のホストゾーンと委任【有料】（実施済み）

> **有料:** ホストゾーンを作ると月0.50ドルかかる。作成から12時間以内に削除すればかからない。

この手順はコンソールで実施した。同じことをするCLIは後ろに載せる。

1. Route 53で「ホストゾーンの作成」を開く。
2. ドメイン名を `aws.devil-code.com`、タイプを「パブリックホストゾーン」にして作る。
3. NSレコードの値4本を控える。最初からあるNSとSOAは変更しない。

   ![Route 53でaws.devil-code.comのホストゾーンが作成され、NSとSOAの2レコードが表示されている](images/step1-route53-hosted-zone.png)

   *ホストゾーン作成直後の画面。NSの行の4つの値を、次の手順でCloudflareに登録する。*

4. Cloudflareで `devil-code.com` の「DNS」→「レコード」を開く。
5. タイプ `NS`、名前 `aws` で、4本を1件ずつ登録する。

   ![CloudflareのDNSレコード一覧で、名前がawsのNSレコードが4件登録されている](images/step1-cloudflare-ns.png)

   *Cloudflareへの登録後の画面。表の見出しと `aws` の4行だけを抜き出している。ほかのレコードは省略。*

<details>
<summary>CLIで作る場合（実施済みなら実行しない。ホストゾーンが2つになる）</summary>

```text
aws route53 create-hosted-zone --name "$DOMAIN" \
  --caller-reference "$(date +%s)" \
  --query 'DelegationSet.NameServers' --output text
```

`--caller-reference` は、同じリクエストの二重実行を防ぐための一意な文字列。Cloudflareへの登録は画面で行う。

</details>

作ったホストゾーンのIDを取り出して保存する。以降の手順で使う。

```bash
ZONE_ID=$(aws route53 list-hosted-zones-by-name --dns-name "$DOMAIN" \
  --query "HostedZones[?Name=='$DOMAIN.'].Id | [0]" --output text)
save ZONE_ID
echo "$ZONE_ID"
```

**確認:** Route 53の4本が返る。→ 確認済み

```bash
curl -s "https://dns.google/resolve?name=$DOMAIN&type=NS" | jq -r '.Answer[].data'
```

**別の案:** CloudflareにCNAMEを1本置くだけでも公開でき、ホストゾーン代もかかりません。今回はRoute 53のAliasと委任を試すため、この構成にします。

参考: [Cloudflare: Delegate subdomains](https://developers.cloudflare.com/dns/manage-dns-records/how-to/subdomains-outside-cloudflare/)

## 手順2: ACM証明書【無料】（実施済み）

CloudFrontで使う証明書は**米国東部（バージニア北部）us-east-1**に必要。この手順だけ `--region us-east-1` を付ける。

1. 証明書をリクエストする。発行済みや検証待ちのものがあれば、作らずにそれを使う。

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

   何も表示されなければ成功。`--validation-method DNS` は、指定されたCNAMEをDNSに置けるかどうかで、ドメインの持ち主か確かめる方法。

2. 10秒ほど待ち、検証用のCNAMEをRoute 53に作る。

   ```bash
   aws acm describe-certificate --region us-east-1 --certificate-arn "$CERT_ARN" \
     --query 'Certificate.DomainValidationOptions[0].ResourceRecord' --output json |
   jq '{Changes: [{Action: "UPSERT", ResourceRecordSet:
        {Name, Type, TTL: 300, ResourceRecords: [{Value}]}}]}' > ~/handson/validation.json

   aws route53 change-resource-record-sets --hosted-zone-id "$ZONE_ID" \
     --change-batch file://$HOME/handson/validation.json \
     --query 'ChangeInfo.Status' --output text
   ```

   ACMが指定したCNAMEを読み取り、Route 53に渡す形のJSONに直して登録している。`UPSERT` は「なければ作り、あれば上書き」。`PENDING` と出れば受け付けられている。

3. 発行を待つ。

   ```bash
   aws acm wait certificate-validated --region us-east-1 --certificate-arn "$CERT_ARN" && echo 発行済み
   ```

**確認:** `ISSUED` と表示される。

```bash
aws acm describe-certificate --region us-east-1 --certificate-arn "$CERT_ARN" \
  --query 'Certificate.[DomainName,Status]' --output text
```

![CloudShellで証明書のリクエスト、検証用CNAMEの登録、発行待ちを実行し、「発行済み」と表示されている](images/step2-acm-issued.png)

*実施したときの画面。書き換える前のコマンドなので書き方は少し違うが、していることは同じ。*

- 検証に最大30分かかることがある。今回はCNAMEの登録から2分以内に発行された。72時間以内に検証できないと失敗し、リクエストし直しになる。
- 検証用CNAMEは消さない。自動更新に使われる。

参考: [ACM: DNS validation](https://docs.aws.amazon.com/acm/latest/userguide/dns-validation.html)

## 手順3: S3バケット【有料】（実施済み）

> **有料:** 保存した容量とリクエスト数に応じてかかる。このサイトの大きさならごくわずか。

1. バケットを作る。名前は世界中で重複できないので、日付と乱数を付ける。

   ```bash
   BUCKET="aws-devil-code-com-$(date +%Y%m%d)-$RANDOM"
   aws s3api create-bucket --bucket "$BUCKET" \
     --create-bucket-configuration LocationConstraint="$AWS_REGION" > /dev/null &&
   save BUCKET && echo "$BUCKET"
   ```

   `LocationConstraint` がバケットを置くリージョン。CloudFrontのオリジンはどのリージョンでもよい。

2. パブリックアクセスのブロックを4項目ともオンにする。新しいバケットは最初からオンだが、明示しておく。

   ```bash
   aws s3api put-public-access-block --bucket "$BUCKET" \
     --public-access-block-configuration \
     BlockPublicAcls=true,IgnorePublicAcls=true,BlockPublicPolicy=true,RestrictPublicBuckets=true
   ```

<details>
<summary>コンソールで作る場合（上の1と2の代わり）</summary>

S3の「バケットを作成」で次のように設定する。

| 項目 | 値 |
|---|---|
| リージョン | アジアパシフィック（シドニー）ap-southeast-2 |
| バケットタイプ | 汎用 |
| バケット名前空間 | グローバル名前空間 |
| バケット名 | 世界中で重複しない名前。小文字、数字、ハイフンだけを使う |
| オブジェクト所有者 | ACL無効 |
| パブリックアクセスをすべてブロック | オン |
| バージニング | 無効 |
| 暗号化 | SSE-S3（最初の値のまま） |
| 静的ウェブサイトホスティング | 有効にしない（作成後のプロパティ画面の項目） |

「アカウントのリージョナル名前空間」が推奨と表示されるが、バケット名の末尾にアカウントIDが入る。画面やコードを公開するこの手順では、グローバル名前空間を選ぶ（参考: [バケットの名前空間](https://docs.aws.amazon.com/AmazonS3/latest/userguide/gpbucketnamespaces.html)）。

![バケット作成画面。シドニー、汎用、グローバル名前空間が選ばれている](images/step3-s3-general.png)

![パブリックアクセスをすべてブロックがオン、バージニングが無効になっている](images/step3-s3-block-public-access.png)

*作成前の設定画面から、リージョンと名前、公開ブロックとバージニングの部分を抜き出している。*

作成後、プロパティ画面の一番下で、静的ウェブサイトホスティングが「無効」になっていることを確かめる。画面はAmplifyを勧めるが、今回はS3とCloudFrontを自分で組み合わせて学ぶので使わない。

![S3の静的ウェブサイトホスティングが無効と表示されている](images/step3-s3-website-hosting-off.png)

作ったら、CloudShellで名前を保存する。`aws-devil-code-com` で始まるバケットを探している。

```text
BUCKET=$(aws s3api list-buckets \
  --query "Buckets[?starts_with(Name,'aws-devil-code-com')].Name | [0]" --output text)
save BUCKET; echo "$BUCKET"
```

</details>

**確認:** 4項目とも `true` で、リージョンが `ap-southeast-2`。

```bash
aws s3api get-public-access-block --bucket "$BUCKET" --query PublicAccessBlockConfiguration
aws s3api get-bucket-location --bucket "$BUCKET" --output text
```

![CloudShellで、公開ブロックが4項目ともtrue、リージョンがap-southeast-2と表示されている](images/step3-s3-verified.png)

*実施したときの画面。バケットはコンソールで作り、CloudShellで名前の保存と確認をした。*

**別の案:** ウェブサイトホスティングを使うとサブディレクトリの `index.html` は解決されますが、そのエンドポイントではOACを使えません。今回はバケットを非公開に保つことを優先します。

## 手順4: CloudFront + OAC【無料枠あり】（実施済み）

> **無料枠あり:** 月1TB、1,000万リクエストを超えると課金される。

1. OAC（オリジンアクセスコントロール）を作る。CloudFrontがS3へのリクエストに署名するための設定。

   ```bash
   OAC_ID=$(aws cloudfront create-origin-access-control \
     --origin-access-control-config \
     Name=aws-devil-code-com,SigningProtocol=sigv4,SigningBehavior=always,OriginAccessControlOriginType=s3 \
     --query 'OriginAccessControl.Id' --output text)
   save OAC_ID; echo "$OAC_ID"
   ```

2. ディストリビューションの設定ファイルを作る。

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
   jq -e . ~/handson/dist.json > /dev/null && echo JSONは正しい形
   ```

   | 設定 | 意味 |
   |---|---|
   | `DefaultRootObject` | `/` へのアクセスで返すファイル。先頭に `/` を付けると403の原因になる |
   | `Aliases` と `ViewerCertificate` | 独自ドメインと、手順2の証明書 |
   | `OriginAccessControlId` | 1で作ったOAC |
   | `OriginAccessIdentity` が空 | 旧方式のOAIは使わない |
   | `ViewerProtocolPolicy` | HTTPで来たらHTTPSへ転送する |
   | `CachePolicyId` | AWSが用意した `CachingOptimized`。標準で24時間キャッシュする |

   AWS WAFは指定していない。プロジェクト型のアカウントでは、CloudFrontと組み合わせて使えないため。定額プランにも加入しないので、料金は従量課金になる。

3. ディストリビューションを作る。

   ```bash
   DIST_ID=$(aws cloudfront create-distribution \
     --distribution-config file://$HOME/handson/dist.json \
     --query 'Distribution.Id' --output text)
   save DIST_ID; echo "$DIST_ID"
   ```

4. このディストリビューションだけに、バケットの読み取りを許可する。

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

   `Condition` がないと、ほかの人のCloudFrontからも読めてしまうおそれがある。

5. 世界中の拠点への反映を待つ。

   ```bash
   aws cloudfront wait distribution-deployed --id "$DIST_ID" && echo 反映済み
   ```

**確認:** 状態が `Deployed`、ドメインが `aws.devil-code.com`、OACのIDが1と同じ。

```bash
aws cloudfront get-distribution --id "$DIST_ID" --output json \
  --query 'Distribution.{Status:Status,Alias:DistributionConfig.Aliases.Items[0],OAC:DistributionConfig.Origins.Items[0].OriginAccessControlId}'
```

実施したときの結果:

```json
{
    "Status": "Deployed",
    "Alias": "aws.devil-code.com",
    "OAC": "E1WOYN13GXC96W"
}
```

表示の確認は手順6で行う。支出上限に近づいていると、ディストリビューションの新規作成は止められる。

参考: [S3オリジンへのアクセス制限](https://docs.aws.amazon.com/AmazonCloudFront/latest/DeveloperGuide/private-content-restricting-access-to-s3.html) / [デフォルトルートオブジェクト](https://docs.aws.amazon.com/AmazonCloudFront/latest/DeveloperGuide/DefaultRootObject.html) / [マネージドキャッシュポリシー](https://docs.aws.amazon.com/AmazonCloudFront/latest/DeveloperGuide/using-managed-cache-policies.html) / [定額プラン](https://docs.aws.amazon.com/AmazonCloudFront/latest/DeveloperGuide/flat-rate-pricing-plan.html)

## 手順5: Route 53のAlias【無料】（実施済み）

> CloudFront宛てのAliasへのクエリは無料。ホストゾーン代は手順1のとおり。

`aws.devil-code.com` への問い合わせに、CloudFrontのIPアドレスを返すようにする。AはIPv4、AAAAはIPv6。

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

- `Z2FDTNDATAQYW2` は、CloudFront宛てのAliasで必ず使う固定のID。自分のホストゾーンのIDではない。
- ホストゾーンの頂点（`aws.devil-code.com` そのもの）にはCNAMEを置けない。Aliasなら置ける。

**確認:** 両方でIPアドレスが返る。

```bash
for type in A AAAA; do
  echo "== $type"
  curl -s "https://dns.google/resolve?name=$DOMAIN&type=$type" | jq -r '.Answer[]?.data'
done
```

実施したときの結果:

```text
== A
3.175.115.123
3.175.115.118
3.175.115.13
3.175.115.37
== AAAA
2600:9000:2927:5200:1c:d7e3:c580:93a1
（ほか7件）
```

参考: [AliasTarget](https://docs.aws.amazon.com/Route53/latest/APIReference/API_AliasTarget.html)

## 手順6: ビルドと配信、403の再現と修正【有料】（実施済み）

> **有料:** S3へのアップロードはリクエスト数に応じてかかる（ごくわずか）。
> **無料枠あり:** invalidationは月1,000パス、CloudFront Functionsは月200万回まで無料。

### 6-1. リポジトリとNode.jsを用意する（最初の1回）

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

Astroには22.23.4以上の偶数版のNode.jsが必要。最初から入っている版が合わないときだけ、nvmで `.nvmrc` の版（24系）を入れる。

### 6-2. ビルドしてS3に置く

```bash
cd ~/aws-astro-static-site
npm ci --cache /tmp/npm-cache
npm run build
aws s3 sync dist/ "s3://$BUCKET/" --delete --dryrun
```

`--dryrun` は、何をするかを表示するだけで実行しない。`--delete` はバケット側にしかないファイルを消すので、先に出力を見る。問題なければ実行する。

```bash
aws s3 sync dist/ "s3://$BUCKET/" --delete
aws cloudfront create-invalidation --distribution-id "$DIST_ID" --paths "/*" \
  --query 'Invalidation.Status' --output text
```

`create-invalidation` は、CloudFrontに残っている古いキャッシュを消す。

- CloudShellの保存容量は1GB。npmのキャッシュは、セッション終了時に消える `/tmp` に置いて節約する。
- 20〜30分操作しないとセッションが切れる。`$HOME` の中身は残るので、`source ~/handson/env.sh` から続ける。
- サイトを更新したときは、先に `git pull` する。

### 6-3. わざと失敗を確かめる

```bash
for path in / /about/ /about; do
  printf '%-8s %s\n' "$path" "$(curl -s -o /dev/null -w '%{http_code}' "https://$DOMAIN$path")"
done
```

予想: `/` は200、`/about/` と `/about` は403。デフォルトルートオブジェクトはサブディレクトリに効かず、S3に `about/` というオブジェクトもないため。一覧権限（`s3:ListBucket`）がないと、S3は「存在しない」を404ではなく403で返す。

![aws.devil-code.comのトップにHello Worldが表示されている](images/step6-top-ok.png)

![/about/を開くとAccessDeniedと表示される](images/step6-about-403.png)

*直す前の画面。トップは表示され、`/about/` は AccessDenied になる。*

S3のURLを直接開いても AccessDenied になる。こちらは**意図どおり**で、CloudFrontを通さない読み取りを防げている。

![S3のURLを直接開くとAccessDeniedと表示される](images/step6-s3-direct-403.png)

*バケットのファイルを直接開いた画面。リクエストIDなどは省略。*

### 6-4. 直す

CloudFront Functionsで、`/about/` を `/about/index.html` に書き換えてからS3へ渡す。

1. 関数を書く。`____` の2か所を自分で埋める。

   ```bash
   cat > ~/handson/index-rewrite.js <<'EOS'
   async function handler(event) {
     var request = event.request;
     var uri = request.uri;

     if (uri.endsWith('/')) {
       request.uri += '____';   // 1: /about/ のとき、何を足す？
     } else if (!uri.includes('.')) {
       request.uri += '____';   // 2: /about のとき、何を足す？
     }
     return request;
   }
   EOS
   vi ~/handson/index-rewrite.js
   ```

   viは、`i` で入力を始め、`Esc` を押してから `:wq` と `Enter` で保存して閉じる。

   間違えやすい点: `+=` は、今のURLの**後ろに足す**。`/about` のとき `/about/index.html` を足すと、`/about/about/index.html` になってしまう。

   <details>
   <summary>答え</summary>

   1は `index.html`、2は `/index.html`。次のコマンドで埋められる。

   ```text
   sed -i "/1:/s#____#index.html#; /2:/s#____#/index.html#" ~/handson/index-rewrite.js
   ```

   もとにした公式サンプル: [CloudFront Functions: Add index.html](https://docs.aws.amazon.com/AmazonCloudFront/latest/DeveloperGuide/example_cloudfront_functions_url_rewrite_single_page_apps_section.html)

   </details>

2. 関数を登録して、3つのURLで試す。この時点では開発用（DEVELOPMENT）で、サイトには影響しない。書き直したときも、同じコマンドで上書きして試せる。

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
     jq -r '.TestResult | if (.FunctionErrorMessage // "") != "" then "エラー: " + .FunctionErrorMessage
       else (.FunctionOutput | fromjson | .request.uri) end'
   done
   ```

   `/about/` と `/about` が `/about/index.html` になり、`/favicon.svg` は変わらなければよい。

   `ETAG` は「自分が見た版から変わっていないこと」を確かめるための値で、CloudFrontの更新や削除で必要になる。

3. 関数を発行し、ディストリビューションに関連付ける。反映を待ち、403のキャッシュを消す。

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
   aws cloudfront wait distribution-deployed --id "$DIST_ID" && echo 反映済み

   INV_ID=$(aws cloudfront create-invalidation --distribution-id "$DIST_ID" --paths "/*" \
     --query 'Invalidation.Id' --output text)
   aws cloudfront wait invalidation-completed --distribution-id "$DIST_ID" --id "$INV_ID" && echo キャッシュ削除済み
   ```

   `update-distribution` は設定全体の置き換えなので、今の設定を取り出し、関数の部分だけ足して送り返している。

**確認:** 上の3つが200、S3への直接アクセスだけが403になる。

```bash
for url in "https://$DOMAIN/" "https://$DOMAIN/about/" "https://$DOMAIN/about" \
  "https://$BUCKET.s3.$AWS_REGION.amazonaws.com/index.html"; do
  echo "$(curl -s -o /dev/null -w '%{http_code}' "$url") $url"
done
```

実施したときの結果:

```text
200 https://aws.devil-code.com/
200 https://aws.devil-code.com/about/
200 https://aws.devil-code.com/about
403 https://aws-devil-code-com-20270102.s3.ap-southeast-2.amazonaws.com/index.html
```

![直したあとの/about/に、Aboutの見出しとトップへのリンクが表示されている](images/step6-about-ok.png)

*直したあとに `https://aws.devil-code.com/about/` を開いたときのページ。ブラウザの自動操作で撮ったので、アドレスバーは写っていない。*

参考: [CloudShellの制限](https://docs.aws.amazon.com/cloudshell/latest/userguide/limits.html) / [CloudShellの環境](https://docs.aws.amazon.com/cloudshell/latest/userguide/vm-specs.html) / [関数の関連付け](https://docs.aws.amazon.com/AmazonCloudFront/latest/DeveloperGuide/associate-function.html)

## 手順7: 片付け（課金を止める）

> **この手順のコマンドは、実際のAWSでは実行していない。** 実際の片付けは、Terraformの `destroy` とCLIで行った。実行したコマンドと結果は[2周目の記録の「片付け」](terraform.md#片付け)にある。

このサイトはハンズオンの終了時に停止するので、最後に行う。**削除は元に戻せない。** ホストゾーンは、残っている限り毎月0.50ドルかかる。

1. `source ~/handson/env.sh` を実行し、消す対象を確かめる。

   ```bash
   source ~/handson/env.sh
   echo "ドメイン: $DOMAIN / バケット: $BUCKET / ディストリビューション: $DIST_ID / ゾーン: $ZONE_ID"
   ```

   どれか空なら、先に進まない。

2. AとAAAAのレコードを消す。

   ```bash
   aws route53 list-resource-record-sets --hosted-zone-id "$ZONE_ID" --output json |
   jq '{Changes: [.ResourceRecordSets[] | select(.Type == "A" or .Type == "AAAA") |
        {Action: "DELETE", ResourceRecordSet: .}]}' > ~/handson/delete-alias.json
   aws route53 change-resource-record-sets --hosted-zone-id "$ZONE_ID" \
     --change-batch file://$HOME/handson/delete-alias.json --query 'ChangeInfo.Status' --output text
   ```

3. ディストリビューションを無効にし、反映を待ってから消す。有効なままでは消せない。

   ```bash
   ETAG=$(aws cloudfront get-distribution-config --id "$DIST_ID" --query ETag --output text)
   aws cloudfront get-distribution-config --id "$DIST_ID" --query DistributionConfig --output json |
   jq '.Enabled = false' > ~/handson/dist-off.json
   aws cloudfront update-distribution --id "$DIST_ID" --if-match "$ETAG" \
     --distribution-config file://$HOME/handson/dist-off.json \
     --query 'Distribution.DistributionConfig.Enabled' --output text
   aws cloudfront wait distribution-deployed --id "$DIST_ID" && echo 反映済み

   ETAG=$(aws cloudfront get-distribution-config --id "$DIST_ID" --query ETag --output text)
   aws cloudfront delete-distribution --id "$DIST_ID" --if-match "$ETAG" && echo 削除済み
   ```

4. 関数とOACを消す。

   ```bash
   ETAG=$(aws cloudfront describe-function --name index-rewrite --query ETag --output text)
   aws cloudfront delete-function --name index-rewrite --if-match "$ETAG" && echo 関数を削除

   ETAG=$(aws cloudfront get-origin-access-control --id "$OAC_ID" --query ETag --output text)
   aws cloudfront delete-origin-access-control --id "$OAC_ID" --if-match "$ETAG" && echo OACを削除
   ```

5. 証明書とバケットを消す。`s3 rb --force` は、中身をすべて消してからバケットを消す。

   ```bash
   aws acm delete-certificate --region us-east-1 --certificate-arn "$CERT_ARN" && echo 証明書を削除
   aws s3 rb "s3://$BUCKET" --force
   ```

6. **Cloudflareで `aws` のNSレコード4件を消し**、TTL（300秒）が過ぎるまで待つ。

   ホストゾーンを先に消すと、委任だけが残り、第三者にサブドメインを乗っ取られるおそれがある。次のコマンドで何も返らなくなってから進む。

   ```bash
   curl -s "https://dns.google/resolve?name=$DOMAIN&type=NS" | jq -r '.Answer[]?.data'
   ```

7. 残った検証用CNAMEと、ホストゾーンを消す。NSとSOA以外のレコードが残っていると消せない。

   ```bash
   aws route53 list-resource-record-sets --hosted-zone-id "$ZONE_ID" --output json |
   jq '{Changes: [.ResourceRecordSets[] | select(.Type != "NS" and .Type != "SOA") |
        {Action: "DELETE", ResourceRecordSet: .}]}' > ~/handson/delete-rest.json
   aws route53 change-resource-record-sets --hosted-zone-id "$ZONE_ID" \
     --change-batch file://$HOME/handson/delete-rest.json --query 'ChangeInfo.Status' --output text
   aws route53 delete-hosted-zone --id "$ZONE_ID" --query 'ChangeInfo.Status' --output text
   ```

**確認:** どれも空、または `None` になる。

```bash
aws cloudfront list-distributions --query "DistributionList.Items[?Id=='$DIST_ID'].Id" --output text
aws s3api list-buckets --query "Buckets[?Name=='$BUCKET'].Name" --output text
aws acm list-certificates --region us-east-1 --query "CertificateSummaryList[?DomainName=='$DOMAIN'].DomainName" --output text
aws route53 list-hosted-zones-by-name --dns-name "$DOMAIN" --query "HostedZones[?Name=='$DOMAIN.'].Name" --output text
```

すべて消えたら、`rm -r ~/handson ~/aws-astro-static-site` でCloudShellの作業ファイルも消せる。

参考: [Route 53: Deleting a public hosted zone](https://docs.aws.amazon.com/Route53/latest/DeveloperGuide/DeleteHostedZone.html) / [CloudFront: Delete a distribution](https://docs.aws.amazon.com/AmazonCloudFront/latest/DeveloperGuide/HowToDeleteDistribution.html)

## 実施の記録

実測した値だけを書く。

| 日付 | 手順 | かかった時間 | 詰まった点と解決方法 |
|---|---|---|---|
| 2027-01-02 | 2 | CNAME登録から発行まで2分以内 | **ACMのコンソールで us-east-1 を開けない。**「リージョンは利用できません」と出て、高度な機能の有効化を勧められた。原因は、リージョンがシドニーに固定されるプロジェクト型アカウントだったこと。公開されているポリシーでは us-east-1 のACM操作は拒否されていないため、CloudShellからCLIで発行する方法に変えたところ、発行できた |
| 2027-01-02 | 6 | — | **`/about/` が403になる。** S3に `about/` というオブジェクトはなく、デフォルトルートオブジェクトは `/` にしか効かないため。CloudFront Functionsで `/about/index.html` に書き換えて200になった |
| 2027-01-02 | 6 | — | **関数でURLが二重になった。** `+=` が後ろに足す動きだと気づかず、`/about` に `about` を含む文字列を足していた。足りない部分だけを足す形に直した。発行前に `test-function` で試したので、サイトには影響しなかった |
| 2027-01-02 | 1〜6 | 約2時間20分 | 準備を始めてから3つのURLが200になるまでの経過時間。待ち時間と、手順書やサイトの準備も含む |
| 2027-01-02 | 2周目 | 検証1: 削除から停止まで24秒、`apply` 43秒、`apply` の終了から復旧まで2分48秒 | AliasのAとAAAAをCLIで消してサイトを止め、`terraform apply` で戻した。詳細は[2周目の記録](terraform.md) |
| 2027-01-02 | 2周目 | 検証2: 11件の削除4分41秒、作成4分14秒、作成の開始から200まで4分57秒 | Terraformで全部消して作り直した。時間のほとんどはCloudFrontのディストリビューション（削除3分17秒、作成2分50秒） |
| 2027-01-02 | 片付け | 11件の削除4分28秒 | **状態ファイル用のバケットがすぐに消せない。** バージョニングが有効で、バージョン37件と削除マーカー21件が残っていた。全部消してからバケットを消した。CloudflareのNS、ホストゾーンの順に消し、アカウント全体で残りが0件であることを確かめた |
