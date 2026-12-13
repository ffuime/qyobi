# QYOBI

いろいろな小さなアプリをまとめて入れておくiOSアプリ。SideStoreで配信。

## インストール

最新のIPA: https://github.com/ffuime/qyobi/releases/latest/download/QYOBI.ipa

SideStoreの「+」からこのURLを読み込むか、ダウンロードしたIPAを開く。

## ビルド

`main` にpushすると GitHub Actions が署名なしIPAをビルドし、Releaseに添付する。
Xcodeプロジェクトは [XcodeGen](https://github.com/yonaskolb/XcodeGen) で `project.yml` から生成する。

## アプリを追加するには

1. `QYOBI/MiniApps/` に画面を作る
2. `QYOBI/Portal/MiniApp.swift` の `MiniAppRegistry.all` に1件追加し、`destination(for:)` と `widget(for:)` に画面をつなぐ。アプリの設定はそのアプリの中に置く

## ディープリンク

| URL | 動作 |
| --- | --- |
| `qyobi://` | アプリタブのトップ |
| `qyobi://<アプリid>` | そのアプリを開く（`qyobi://flicul`） |
| `qyobi://widgets` | ウィジェットタブ |
| `qyobi://search?q=語句` | 検索タブを語句入りで開く |

ホームのアイコン長押し →「リンクをコピー」でも取得できる。

## 入っているアプリ

### Flicul（フリック電卓）

- キーは上から `1 2 3` / `4 5 6` / `7 8 9` / `0（2つ分） .`
- 5をフリック：左 `+`・上 `×`・右 `÷`・下 `−`
- 8をフリック：左 `(`・右 `)`
- 入力と同時に計算。結果の長押しでクリアし、その計算は履歴に残る
- 5と8以外のどこでも、左にフリックするとカーソルの前の1文字が消える
- 計算式の `_` が入力位置。計算式の文字をタップするか、計算式より上のエリアを左右にスライドすると動く
- フリック中に指を離しすぎると、その入力は取り消される
- 右上のボタンか、画面の右端からのスワイプで履歴のサイドバーが右から開く。画面の左端から右へスワイプするとQYOBIに戻る

## 画面遷移

アプリは各タブのNavigationStackで、標準のpush遷移で開く（ナビゲーションバーもそのまま遷移する）。アプリの中ではタブバーと戻るボタンを隠し、左端からのスワイプで戻る。アプリは自分のボタンを `.toolbar` で足す
