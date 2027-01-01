# aws-astro-static-site

Astroの静的サイトを、S3 + CloudFront + ACM + Route 53で `https://aws.devil-code.com` に公開するハンズオンです。

**状態:** 作業中。サイト本体はできていますが、AWSへの公開はこれからです。

- 手順、構成図、費用、片付け方: [docs/hands-on.md](docs/hands-on.md)

## 動かし方

Node.js 22.23.4以上が必要です（奇数版は非対応）。

```bash
npm ci
npm run dev
```
