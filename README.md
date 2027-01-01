日本語 | [English](README.en.md)

# aws-astro-static-site

Astroの静的サイトを、S3 + CloudFront + ACM + Route 53で公開するハンズオンです。

公開先: `aws.devil-code.com`

> **このサイトはハンズオンの終了後に停止します。** 停止後は上のドメインでは表示できません。公開できていたときの画面を下に残しています。

![aws.devil-code.comのトップにHello Worldが表示されている](docs/images/step6-top-ok.png)

*2027-01-02に公開を確認したときの画面。*

## 課題

静的サイトを独自ドメインのHTTPSで公開したい。ただし、次の条件を満たす。

- S3バケットは非公開のままにし、CloudFrontを通さない読み取りを防ぐ。
- 親ドメイン `devil-code.com` のDNSはCloudflareに残し、サブドメインだけをAWSで管理する。
- `/about/` のようなサブディレクトリのURLも表示できる。

## 構成

![構成図。閲覧者はCloudflare DNSで名前解決し、委任先のRoute 53のAliasからCloudFrontにHTTPSで接続する。CloudFrontはus-east-1のACM証明書とCloudFront Functionsを使い、シドニーの非公開S3バケットをOACの署名付きリクエストで読む](docs/images/architecture.ja.png)

*AWS公式のアーキテクチャアイコン（2026年7月31日版）を使用。編集用のSVG: [architecture.ja.svg](docs/images/architecture.ja.svg)*

## 選んだ理由

| 選んだもの | 選ばなかった案 | 理由 |
|---|---|---|
| 非公開のS3 + OAC | S3の静的ウェブサイトホスティング | ウェブサイトエンドポイントではOACを使えず、バケットを非公開に保てないため |
| Route 53へのサブドメイン委任 + Alias | CloudflareにCNAMEを1本置く | CNAMEのほうが安くて簡単。今回は委任とAliasを実際に試すために選んだ |
| CloudFront Functions | Lambda@Edge | URLの書き換えだけなら軽い関数で足りるため。今回のアカウントではLambda@Edgeは使えない |
| ACM証明書（us-east-1） | 外部の証明書の取り込み | CloudFrontにそのまま設定でき、自動で更新されるため |

## 動かし方

手元で表示する場合。Node.js 22.23.4以上が必要です（奇数版は非対応）。

```bash
npm ci
npm run dev
```

AWSに公開する場合は、[手順書](docs/hands-on.md)のコマンドをAWS CloudShellで順に実行します。

## 費用

2027-01-02に公式情報で確認した料金です。クレジットを使う前の金額です。

- **【有料】** Route 53のホストゾーン: 月0.50ドル
- **【有料】** Route 53のクエリ、S3: 使った分だけ。この規模ならごくわずか
- 【無料枠あり】 CloudFront、CloudFront Functions、invalidation: 無料枠の中なら0ドル
- 【無料】 ACM証明書、CloudShell、CloudFront宛てのAlias

単価と出典は[手順書の「費用の目安」](docs/hands-on.md)にあります。

## 削除手順

ホストゾーンは、残っている限り毎月課金されます。このサイトも、ハンズオンが終わったら停止します。[手順書の「手順7: 片付け」](docs/hands-on.md)の順に消します。CloudflareのNSレコードは、ホストゾーンより先に消してください。
