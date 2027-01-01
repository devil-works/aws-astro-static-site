# 手順書: Astro静的サイトをAWSで公開する（1周目・コンソール）

`https://aws.devil-code.com` で、AstroのサイトをS3 + CloudFront + ACM + Route 53から公開する手順です。

> **この手順書の状態（2027-01-02時点）**
> AWS側の手順2〜7は、公式ドキュメントをもとにした**未実施の計画**です。実施したら「進み具合」を更新し、画面や結果が違った箇所を直します。

## 作業する場所

手元のパソコンにリポジトリは置かない。GitHubにあるものを正とする。

| 手順 | 場所 |
|---|---|
| 1〜5、7 | AWSコンソール（1と7はCloudflareの画面も使う） |
| 6 | AWS CloudShell（コンソール内のターミナル） |

## 進み具合

| 手順 | 内容 | 料金 | 状態 |
|---|---|---|---|
| 0 | Astroサイトを作る | — | 実施済み（2027-01-02） |
| 1 | Route 53のホストゾーンと委任 | **【有料】** | 実施済み（2027-01-02） |
| 2 | ACM証明書 | 【無料】 | 未実施 |
| 3 | S3バケット | **【有料】** | 未実施 |
| 4 | CloudFront + OAC | 【無料枠あり】 | 未実施 |
| 5 | Route 53のAlias | 【無料】 | 未実施 |
| 6 | ビルドと配信、403の再現と修正 | **【有料】** | 未実施 |
| 7 | 片付け | — | 未実施 |

## 構成

```mermaid
flowchart LR
  U[閲覧者] -->|名前解決| CF_DNS[Cloudflare DNS<br/>devil-code.com]
  CF_DNS -->|NSで委任| R53[Route 53<br/>aws.devil-code.com]
  R53 -->|Alias A / AAAA| CDN[CloudFront]
  U -->|HTTPS| CDN
  ACM[ACM証明書<br/>us-east-1] -.-> CDN
  FN[CloudFront Functions<br/>URI書き換え] -.-> CDN
  CDN -->|OACで署名| S3[S3バケット<br/>非公開]
```

## 費用の目安（2027-01-02に公式情報を確認）

料金の表記は3種類。

- **【有料】** 使い始めた時点から課金される
- **【無料枠あり】** 枠の中なら無料。超えた分は課金される
- **【無料】** この手順での使い方なら課金されない

| 表記 | サービス | 費用 | 手順 |
|---|---|---|---|
| **【有料】** | Route 53 ホストゾーン | 月0.50ドル。日割りなし。作成から12時間以内に削除すれば無料（クエリ分は別） | 1 |
| **【有料】** | Route 53 クエリ | 100万件あたり0.40ドル。CloudFront宛てのAliasは無料 | 1、5 |
| **【有料】** | S3（東京リージョン） | 保存は1GBあたり月0.025ドル。PUTなどは1,000件あたり0.0047ドル、GETなどは1万件あたり0.0037ドル | 3、6 |
| 【無料枠あり】 | CloudFront（従量課金） | 月1TB、1,000万リクエストまで無料 | 4 |
| 【無料枠あり】 | CloudFront Functions | 月200万回の実行まで無料。超過分は100万回あたり0.10ドル | 6 |
| 【無料枠あり】 | CloudFront invalidation | 月1,000パスまで無料。`/*` は1パスと数える | 6 |
| 【無料】 | ACM証明書 | CloudFrontで使うものは無料 | 2 |
| 【無料】 | CloudShell | 本体は無料。S3などの利用分は別 | 6 |

このサイトは数ファイルだけなので、S3の費用はごくわずか。主な費用はホストゾーンの月0.50ドルになる。無料枠のクレジットがあるアカウントでも、表記はクレジットを使う前の料金で付けている。

出典: [Route 53](https://aws.amazon.com/route53/pricing/) / [ACM](https://aws.amazon.com/certificate-manager/pricing/) / [CloudFront](https://aws.amazon.com/cloudfront/faqs/) / [invalidation](https://docs.aws.amazon.com/AmazonCloudFront/latest/DeveloperGuide/PayingForInvalidation.html) / [CloudShell](https://aws.amazon.com/cloudshell/pricing/) / S3とCloudFront Functionsは[AWS Price List](https://docs.aws.amazon.com/awsaccountbilling/latest/aboutv2/using-the-aws-price-list-bulk-api.html)の公開データ

## 公開リポジトリでの注意

- アクセスキー、パスワード、AWSアカウントID（12桁）、それを含むARNは書かない。
- この手順書では `<バケット名>` `<アカウントID>` `<ディストリビューションID>` と書く。実際の値に置き換えたものはコミットしない。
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

## 手順1: Route 53のホストゾーンと委任【有料】（実施済み）

> **有料:** ホストゾーンを作ると月0.50ドルかかる。作成から12時間以内に削除すればかからない。

1. Route 53で「ホストゾーンの作成」を開く。
2. ドメイン名を `aws.devil-code.com`、タイプを「パブリックホストゾーン」にして作る。
3. NSレコードの値4本を控える。最初からあるNSとSOAは変更しない。
4. Cloudflareで `devil-code.com` の「DNS」→「レコード」を開く。
5. タイプ `NS`、名前 `aws` で、4本を1件ずつ登録する。

**完了条件:** 次のコマンドで、Route 53の4本が返る。→ 確認済み

```bash
dig NS aws.devil-code.com +short
```

**別の案:** CloudflareにCNAMEを1本置くだけでも公開でき、ホストゾーン代もかかりません。今回はRoute 53のAliasと委任を試すため、この構成にします。

参考: [Cloudflare: Delegate subdomains](https://developers.cloudflare.com/dns/manage-dns-records/how-to/subdomains-outside-cloudflare/)

## 手順2: ACM証明書【無料】

1. コンソールのリージョンを**米国東部（バージニア北部）us-east-1**に切り替える。CloudFrontで使う証明書はここに必要。
2. パブリック証明書をリクエストする。ドメイン名は `aws.devil-code.com`、検証方法はDNS検証。
   - エクスポートは有効にしない。秘密鍵をAWSの外へ持ち出すための設定で、CloudFrontで使うだけなら不要。
3. 証明書の画面で「Route 53でレコードを作成」を選び、検証用CNAMEを作る。

**完了条件:** 状態が「発行済み」になる。

- 検証に最大30分かかることがある。72時間以内に検証できないと失敗し、リクエストし直しになる。
- 検証用CNAMEは消さない。自動更新に使われる。

参考: [ACM: DNS validation](https://docs.aws.amazon.com/acm/latest/userguide/dns-validation.html)

## 手順3: S3バケット【有料】

> **有料:** 保存した容量とリクエスト数に応じてかかる。このサイトの大きさならごくわずか。

1. バケットを作る。
2. 「パブリックアクセスをすべてブロック」はオンのままにする。
3. 静的ウェブサイトホスティングは有効にしない。

**完了条件:** ブロックパブリックアクセスが4項目ともオンになっている。

**別の案:** ウェブサイトホスティングを使うとサブディレクトリの `index.html` は解決されますが、そのエンドポイントではOACを使えません。今回はバケットを非公開に保つことを優先します。

## 手順4: CloudFront + OAC【無料枠あり】

> **無料枠あり:** 月1TB、1,000万リクエストを超えると課金される。

1. ディストリビューションを作る。種類は「Single website or app」。
2. オリジンに手順3のバケットを選ぶ。ウェブサイトエンドポイントは選ばない。
3. オリジンアクセスにOACを設定する。
4. 代替ドメイン名に `aws.devil-code.com`、証明書に手順2のものを設定する。
5. デフォルトルートオブジェクトを `index.html` にする。先頭に `/` を付けると403の原因になる。
6. バケットポリシーを確認する。なければ次の内容を追加する。

```json
{
  "Version": "2012-10-17",
  "Statement": [
    {
      "Sid": "AllowCloudFrontServicePrincipalReadOnly",
      "Effect": "Allow",
      "Principal": { "Service": "cloudfront.amazonaws.com" },
      "Action": "s3:GetObject",
      "Resource": "arn:aws:s3:::<バケット名>/*",
      "Condition": {
        "StringEquals": {
          "AWS:SourceArn": "arn:aws:cloudfront::<アカウントID>:distribution/<ディストリビューションID>"
        }
      }
    }
  ]
}
```

**完了条件:** デプロイが終わり、証明書とOACが設定されている。表示の確認は手順6で行う。

料金プランを選ぶ画面が出たら、先に条件を確認する。公式ドキュメントでは、AWS Free Tierを利用中のアカウントは定額プランの対象外とされている。

参考: [CloudFront: Restrict access to an S3 origin](https://docs.aws.amazon.com/AmazonCloudFront/latest/DeveloperGuide/private-content-restricting-access-to-s3.html) / [Default root object](https://docs.aws.amazon.com/AmazonCloudFront/latest/DeveloperGuide/DefaultRootObject.html) / [定額プラン](https://docs.aws.amazon.com/AmazonCloudFront/latest/DeveloperGuide/flat-rate-pricing-plan.html)

## 手順5: Route 53のAlias【無料】

> CloudFront宛てのAliasへのクエリは無料。ホストゾーン代は手順1のとおり。

ホストゾーン `aws.devil-code.com` に、次の2件を作る。レコード名は空欄にする。すでに作られていれば、宛先だけ確認する。

| タイプ | エイリアス | 宛先 |
|---|---|---|
| A | オン | 手順4のディストリビューション |
| AAAA | オン | 手順4のディストリビューション |

**完了条件:** 両方のコマンドでIPアドレスが返る。

```bash
dig A aws.devil-code.com +short
dig AAAA aws.devil-code.com +short
```

## 手順6: ビルドと配信、403の再現と修正【有料】

> **有料:** S3へのアップロードはリクエスト数に応じてかかる（ごくわずか）。
> **無料枠あり:** invalidationは月1,000パス、CloudFront Functionsは月200万回まで無料。

AWSコンソール上部のアイコンからCloudShellを開く。コンソールのサインインを引き継ぐので、アクセスキーは作らない。

### 準備（最初の1回）

```bash
node --version
git clone https://github.com/devil-works/aws-astro-static-site.git
cd aws-astro-static-site
```

Node.jsが22.23.4より古い場合や奇数版の場合は、nvmで入れる。版は `.nvmrc` から読まれる。

```bash
curl -o- https://raw.githubusercontent.com/nvm-sh/nvm/v0.42.0/install.sh | bash
. ~/.nvm/nvm.sh
nvm install
node --version
```

### ビルドと配信

```bash
npm ci --cache /tmp/npm-cache
npm run build
aws s3 sync dist/ s3://<バケット名>/ --delete --dryrun
aws s3 sync dist/ s3://<バケット名>/ --delete
aws cloudfront create-invalidation --distribution-id <ディストリビューションID> --paths "/*"
```

- CloudShellの保存容量は1GB。npmのキャッシュは、セッション終了時に消える `/tmp` に置いて節約する。
- 20〜30分操作しないとセッションが切れる。`$HOME` の中身は残るので、開き直して `cd aws-astro-static-site` から続ける。
- サイトを更新したときは、先に `git pull` する。

参考: [CloudShellの制限](https://docs.aws.amazon.com/cloudshell/latest/userguide/limits.html) / [CloudShellの環境](https://docs.aws.amazon.com/cloudshell/latest/userguide/vm-specs.html)

`--delete` はバケット側にしかないファイルを消す。先に `--dryrun` の出力を見る。

### わざと失敗を確かめる

```bash
curl -I https://aws.devil-code.com/
curl -I https://aws.devil-code.com/about/
```

予想: トップは200、`/about/` は403。デフォルトルートオブジェクトはサブディレクトリに効かず、S3に `about/` というオブジェクトもないため。一覧権限（`s3:ListBucket`）がないと、S3は「存在しない」を404ではなく403で返す。

### 直す

CloudFront Functions（ランタイム2.0）で関数を作って発行し、ビヘイビアの「ビューワーリクエスト」に関連付ける。先に自分で書いてから、下の例と比べる。

<details>
<summary>コード例（AWS公式サンプルより）</summary>

```js
async function handler(event) {
    var request = event.request;
    var uri = request.uri;

    // ファイル名がないとき
    if (uri.endsWith('/')) {
        request.uri += 'index.html';
    }
    // 拡張子がないとき
    else if (!uri.includes('.')) {
        request.uri += '/index.html';
    }

    return request;
}
```

出典: [CloudFront Functions: Add index.html](https://docs.aws.amazon.com/AmazonCloudFront/latest/DeveloperGuide/example_cloudfront_functions_url_rewrite_single_page_apps_section.html)

</details>

エラー応答がキャッシュに残っていれば、もう一度invalidationする。

**完了条件:**

- `/`、`/about/`、`/about` がHTTPSで200になる。
- S3のオブジェクトURLへ直接アクセスすると403になる。

## 手順7: 片付け（課金を止める）

使い続けない場合は、次の順で消す。ホストゾーンは、残っている限り毎月0.50ドルかかる。

1. Route 53のA / AAAAレコードを削除する。
2. CloudFrontのディストリビューションを無効にし、反映後に削除する。定額プランに入っている場合は、先にプランを解約する。
3. CloudFront FunctionとOACを削除する。
4. ACM証明書を削除する。
5. S3バケットを空にして削除する。
6. **Cloudflareの `aws` のNSレコード4件を先に削除**し、TTLが切れるまで待つ。
7. ホストゾーンに残った検証用CNAMEを消し、ホストゾーンを削除する。

6と7の順番を逆にすると、委任だけが残り、第三者にサブドメインを乗っ取られるおそれがある。

**完了条件:** 各コンソールに対象のリソースがなく、`dig NS aws.devil-code.com +short` が何も返さない。

参考: [Route 53: Deleting a public hosted zone](https://docs.aws.amazon.com/Route53/latest/DeveloperGuide/DeleteHostedZone.html)

## 実施の記録

実測した値だけを書く。

| 日付 | 手順 | かかった時間 | 詰まった点と解決方法 |
|---|---|---|---|
| | | | |
