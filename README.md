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
2. `QYOBI/Portal/MiniApp.swift` の `MiniAppRegistry.all` に1件追加し、`destination(for:)` に画面をつなぐ
