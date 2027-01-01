<p align="center"><img src="docs/images/readme/ja/banner.webp" alt="MC-Vectorのプラグイン、ファイル、ダッシュボードの画面"></p>

<h3 align="center">自分のMinecraftサーバーを、ターミナルなしで。</h3>

<p align="center"><a href="README.md">English</a> · <b>日本語</b></p>

<p align="center">
  <a href="https://github.com/tukuyomil032/MC-Vector/releases"><img src="https://img.shields.io/github/v/release/tukuyomil032/MC-Vector?filter=native-v*&label=version&color=2f81f7" alt="最新版"></a>
  <img src="https://img.shields.io/badge/macOS_15%2B-Windows_10%2B-555" alt="macOS 15以降、Windows 10以降">
  <a href="#ライセンス"><img src="https://img.shields.io/badge/license-MIT_%2F_AGPLv3-555" alt="MITとAGPLv3"></a>
</p>

<p align="center"><a href="#mac"><b>Macに入れる</b></a> · <a href="#windows"><b>Windows</b></a> · <a href="#ドキュメント"><b>ドキュメント</b></a></p>

https://github.com/user-attachments/assets/cf1f67a3-ed5a-45b0-83a0-1486eb52083a

MC-Vectorは、Minecraftサーバーの作成、起動、日々の管理を自分のパソコンでできるアプリです。やりたいことをアシスタントに伝え、変更の内容を確かめてから許可できます。

## ボタンひとつで起動

CPU、メモリ、TPSがその場でグラフになります。コンソールもすぐ開けます。

<p align="center"><img src="docs/images/readme/ja/server.webp" alt="サーバーが起動し、CPUとメモリのグラフが伸び、コンソールが開く"></p>

## プラグインもワンクリック

Modrinth、Hangar、SpigotMCをまとめて検索できます。サーバーのバージョンに合うかどうかも表示されます。

<p align="center"><img src="docs/images/readme/ja/plugins.webp" alt="WorldEditを検索してインストールする"></p>

## サーバーのファイルを、Finderのように

アイコン、リスト、カラム、ギャラリーの4つの表示があります。移動、名前の変更、圧縮もアプリの中で済みます。

<p align="center"><img src="docs/images/readme/ja/files.webp" alt="ファイル画面がリストからアイコン、ギャラリーへ切り替わる"></p>

## Minecraftを知っているエディター

設定の名前を数文字打つと、候補が出ます。その設定の働き、既定値、追加されたバージョンも分かります。

<p align="center"><img src="docs/images/readme/ja/editor.webp" alt="hardcoreの設定が補完され、選べる値が表示される"></p>

## 何かを変える前にバックアップ

サーバーを丸ごと保存し、いつでも元に戻せます。決めた時間に自動で保存することもできます。

<p align="center"><img src="docs/images/readme/ja/backups.webp" alt="バックアップが作られ、一覧に並ぶ"></p>

## AIは好きなものを

アシスタントにはClaudeとCodexを使えます。macOS 26なら、Apple IntelligenceがMacの中だけで答えます。

<p align="center"><img src="docs/images/readme/ja/apple-intelligence.webp" alt="Apple Intelligenceがインストール済みのプラグインを答える"></p>

## ほかにできること

- ルーターのポートを開けずに、ngrokで友だちを招待する
- Velocity、Waterfall、BungeeCordで複数のサーバーをつなぐ
- サーバーに必要なバージョンのJavaを入れる
- 許可リスト、OP、BANを管理する
- 英語と日本語を切り替える

## インストール

### Mac

```sh
brew tap tukuyomil032/mc-vector https://github.com/tukuyomil032/MC-Vector
brew install --cask tukuyomil032/mc-vector/mc-vector-native
```

[Releases](https://github.com/tukuyomil032/MC-Vector/releases?q=native)から `MC-Vector_Native` のZIPをダウンロードし、アプリを**アプリケーション**フォルダーに入れる方法もあります。macOS 15以降が必要です。

**初めて開くとき**は、Appleの公証を受けていないため、macOSに止められます。**システム設定 › プライバシーとセキュリティ**を開き、下の方にある**このまま開く**を押してください。

### Windows

```sh
scoop bucket add tukuyomil032 https://github.com/tukuyomil032/homebrew-tap
scoop install mc-vector
```

[バージョン2.1.0](https://github.com/tukuyomil032/MC-Vector/releases/tag/v2.1.0)のインストーラーも使えます。その後の更新はアプリが行います。Windows 10以降が必要です。

<details>
<summary>更新、アンインストール、MacでTauri版を使う場合</summary>

MC-Vectorは自分で更新します。Homebrewで更新する場合は、次のコマンドを使います。

```sh
brew upgrade --cask --greedy-auto-updates tukuyomil032/mc-vector/mc-vector-native
```

アンインストールしても、サーバーと設定はディスクに残ります。

```sh
brew uninstall --cask tukuyomil032/mc-vector/mc-vector-native   # Mac
scoop uninstall mc-vector                                       # Windows
```

Tauri版はmacOS 10.15以降でも動きます。

```sh
brew install --cask tukuyomil032/mc-vector/mc-vector
```

以前 `tukuyomil032/tap` から入れた場合は、先にそちらを削除してください。

```sh
brew uninstall --cask tukuyomil032/tap/mc-vector
```

</details>

## 2つの版

| | Native版 | Tauri版 |
|---|---|---|
| 対応OS | macOS 15以降 | Windows 10以降、macOS 10.15以降 |
| 作り | SwiftUI | React |
| AIアシスタント | あり | なし |

上の映像はNative版です。Macではどちらの版も同じサーバーと設定を使うので、いつでも切り替えられます。同時には起動できません。

## ドキュメント

- [使い方ガイド](https://mc-vector-docs.vercel.app/guide/getting-started/installation/)(英語)
- [MC-Vectorの仕組み](docs/README.md)(開発者とAIエージェント向け、英語)
- [開発への参加](CONTRIBUTING.md)(英語)

## 謝辞

アシスタントは[Droppy Code](https://getdroppycode.app)を、最初に流れる映像は[GlassIntroKit](https://github.com/Jiaxu-Li/GlassIntroKit)を元にしています。[Tauri](https://tauri.app/)、[React](https://react.dev/)、[Sparkle](https://sparkle-project.org/)、[STTextView](https://github.com/krzyzanowskim/STTextView)、[Aurora](https://github.com/tornikegomareli/Aurora)も使っています。

MC-VectorはMinecraftの公式製品ではなく、MojangやMicrosoftの承認を受けたものでも、両社と関係のあるものでもありません。

## ライセンス

Tauri版と、両方の版が使うRustのコード(`crates/`)は[MIT License](LICENSE)です。

Native版(`native/`)は**GNU GPL v3.0以降**です。AIアシスタントは、Jordy Spruit(Droppy)によるDroppy Code(https://getdroppycode.app )を改変したもので、第7条に基づく追加条項付きの**GNU AGPL v3.0**で提供されています。そのため、配布しているNative版アプリにはAGPLv3の条件が適用されます。詳しくは[native/README.md](native/README.md#license)(英語)をご覧ください。
