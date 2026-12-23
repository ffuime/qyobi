# QYOBI — Claude向けメモ

PCがなくても（claude.ai/code のクラウドセッションなどから）続きの作業とpushができるように、決まりごとをまとめる。

## 進め方

- 返事も質問も日本語で。不明な点や相談はどんどん訊く
- 変更したら `main` にコミットしてpushしてよい（pushまでが依頼に含まれていることが多い）
- pushすると GitHub Actions（`.github/workflows/build.yml`、`macos-15`、Xcode 26）がビルドし、リリース `build-N` に `QYOBI.ipa` を付ける。SideStoreは `releases/latest/download/QYOBI.ipa` から入れる
- ローカルではビルドできない（Windows／クラウド）。コンパイルの確認はActionsの結果で行う。pushしたらビルドが成功したか確かめて伝える
  - `curl -s https://api.github.com/repos/ffuime/qyobi/actions/runs?per_page=1`
- 実機での確認はユーザーがする。確かめてほしい点を具体的に伝える
- コミットの作成者名は `ffuime`、末尾に `Co-Authored-By` を付ける

## プロジェクト

- SwiftUI、iOS 18以上（Xcode 26 SDK。iOS 26のLiquid Glassは `#available(iOS 26, *)` で分ける）
- XcodeGen：`project.yml` からプロジェクトとInfo.plistを作る（どちらもgitに入れない）。権限の説明文などは `project.yml` の `info.properties` に書く
- `QYOBI/App` 起動、`QYOBI/Portal` ホーム（検索・設定を含む）、`QYOBI/MiniApps/<アプリ>` 各ミニアプリ
- アプリを足すとき：`QYOBI/Portal/MiniApp.swift` の `MiniAppRegistry` に1件と、`destination(for:)` に画面を追加。アイコンは `Assets.xcassets/<名前>Icon.imageset`
- タブはない。ホーム（`QYOBI/Portal/HomeView.swift`）が SwiftUI の `NavigationStack(path: $router.path)`（`QYOBI/App/QYOBIApp.swift`）の一番下で、アプリは `navigationDestination(for: String.self)` でpushして開く。戻るボタン・左端スワイプは標準。アプリは自分のNavigationStackを持たない。アプリの中の遷移は標準の `navigationDestination(item:)`、閉じるのは `dismiss`。検索はホームの `.searchable`
- 触覚フィードバックは `Haptics`（`QYOBI/Portal/Haptics.swift`）経由で鳴らす（設定でオフにできるため）。SwiftUIでは `qyobiHaptic`（`sensoryFeedback` の代わり）。`UIImpactFeedbackGenerator` などを直接使わない
- ホームの長押しメニューはアイコンだけに付ける
- 各アプリの設定はそのアプリの中に置く

## UIの好み

- ネイティブの部品を使う（グループ化したツールバー、標準のシート、標準のpush遷移）。自作のピルなどは避ける
- アイコンの指定は `[SF Symbol名]` の形で来る。その名前をそのまま使う
- 黒背景の完了ボタン（ダークでは白背景）：`.tint(.primary)` ＋ `.foregroundStyle(Color(.systemBackground))`、iOS 26は `.glassProminent`
- シートの閉じるボタンは左上の `xmark`
- 削除はアイコンまで赤

## ミニアプリ

- Flicul（`MiniApps/Flicul`）：フリック電卓
- Memp（`MiniApps/Memp`）：シンプルメモ。本文はUITextViewで、書式は `memp.*` の属性で持ち `MempText.render` で見た目を作る。文字を変える操作は `MempEditorController.replace` を通す（取り消しのため）。日本語の変換中（`markedTextRange`）は本文の属性をさわらない
- Sution（`MiniApps/Sution`）：サブスク管理。支払い日は `SutionSubscription.payments(from:to:)`（更新日から周期ごと。トライアル中は終了日の翌日が更新日）。人気のサービスは `SutionCatalog`、アイコンは `SutionAppStore`（iTunes Search API）。画面は1つ（合計・カレンダー・一覧）で、カレンダーは `SutionCalendarCard`。紙がめくれる動きは `SutionPageCurl.metal`（`layerEffect`。CIでMetal toolchainを取得する）
- Kono（`MiniApps/Kono`）：ToDo。ブランドカラー #E26239。チェックしたものは3秒間 `KonoStore.lingering` でもとのリストに残す（もう一度押すと取り消し）。サブタスクは `parentID` を持つ同じ `KonoTodo`。古いデータも読めるよう `KonoTodo` は `decodeIfPresent` で読む（項目を足したらそこにも足す）
- Prezo（`MiniApps/Prezo`）：PDFを取り込んでスライドとして再生。ブランドカラー #6A5AE0。PDFは `Documents/Prezo` にコピーし、一覧は `decks.json`。再生はフルスクリーンで横向き。アプリは縦固定で、向きは `OrientationLock`（`QYOBI/App/Orientation.swift`）で切り替える（Info.plistは縦横どちらも許可）
- Wisheep（`MiniApps/Wisheep`）：ほしいものリスト。ブランドカラー #A3BFF2（＋ボタンは白黒）。`purchasedAt` が入っていれば購入済み。データは `Documents/Wisheep/wisheep.json`、画像は `images` にJPEG。Amazon・楽天の取り込みは公式APIではなく、`WisheepBrowser` のWKWebViewで開いた商品ページをJavaScript（`script`）で読む。`WisheepItem` も `decodeIfPresent` で読む
- Go（`MiniApps/Go`）：プリセットの次の時刻まであと何分何秒。色は白黒。`ffuime/withdays`（`pokeloot-merge` ブランチ）のGoから移したもの。長押しでプリセット、上下スワイプで明るさ、左右スワイプで曲送り。再生中の曲は `GoMusic`（`MPMusicPlayerController.systemMusicPlayer`）、歌詞は `LRCLIB`（結果はCachesに残す）
