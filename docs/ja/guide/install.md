# 入れ方と最初の起動

MC-VectorをMacに入れ、初めて開くときの警告を通るまでの手順です。

[English](../../guide/install.md)

macOS 15以降のMacが必要です。このガイドではMac版を説明します。Windows版の入れ方は、READMEの[Windows](../../../README.ja.md#windows)にあります。

## 入れる

**Homebrewを使う場合**

```sh
brew tap tukuyomil032/mc-vector https://github.com/tukuyomil032/MC-Vector
brew install --cask tukuyomil032/mc-vector/mc-vector-native
```

**Homebrewを使わない場合**は、[Releases](https://github.com/tukuyomil032/MC-Vector/releases?q=native)から `MC-Vector_Native` のZIPをダウンロードします。ZIPを開き、アプリを**アプリケーション**フォルダに入れます。

## 初めて開く

Appleの公証を受けていないため、最初はmacOSがアプリを止めます。

**1.** MC-Vectorを開き、表示された警告を閉じます。

**2.** **システム設定 › プライバシーとセキュリティ**を開き、下へスクロールします。

**3.** MC-Vectorの横にある**このまま開く**を押し、確認します。

この操作が必要なのは1回だけです。

## ひととおり見る

最初にツアーが始まります。アプリでできることを見ながら、言語などの設定を選べます。続く操作ガイドでは、最初のサーバーを作るときに押す場所が、実際の画面に表示されます。どちらも飛ばせます。

もう一度見るときは、**設定 › 情報**を開き、**ガイド**の**見る**か**始める**を押します。

次は[最初のサーバー](first-server.md)です。

## うまくいかないとき

- **「このまま開く」がない**: アプリを一度開こうとした後にだけ表示されます。もう一度アプリを開いてから、確かめてください。
- **以前Tauri版を使っていた**: 2つの版は同じサーバーを使うため、作ったサーバーはそのまま表示されます。2つを同時には開かないでください。
