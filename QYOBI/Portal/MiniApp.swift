import SwiftUI

/// アプリのアイコン。SF Symbolか、アセットカタログの画像。
enum MiniAppIconSource: Hashable {
    case symbol(String)
    case image(String)
}

/// QYOBIに入っている小さなアプリ1つ分の情報。
struct MiniApp: Identifiable, Hashable {
    let id: String
    let name: String
    let icon: MiniAppIconSource
    let keywords: [String]
}

/// アプリを増やすときはここに1件足し、`destination(for:)` に画面を追加する。
/// `id` はディープリンク（qyobi://<id>）にも使われる。アプリの設定はそのアプリの中に置く。
enum MiniAppRegistry {
    static let all: [MiniApp] = [
        MiniApp(
            id: "flicul",
            name: "Flicul",
            icon: .image("FliculIcon"),
            keywords: ["flicul", "calculator", "電卓", "でんたく", "計算", "フリック"]
        ),
        MiniApp(
            id: "memp",
            name: "Memp",
            icon: .image("MempIcon"),
            keywords: ["memp", "memo", "note", "メモ", "めも", "ノート", "フォルダ"]
        ),
        MiniApp(
            id: "sution",
            name: "Sution",
            icon: .image("SutionIcon"),
            keywords: ["sution", "subscription", "サブスク", "さぶすく", "定期", "支払い", "更新日"]
        ),
        MiniApp(
            id: "kono",
            name: "Kono",
            icon: .image("KonoIcon"),
            keywords: ["kono", "todo", "task", "ToDo", "タスク", "やること", "チェック", "リスト"]
        ),
        MiniApp(
            id: "prezo",
            name: "Prezo",
            icon: .image("PrezoIcon"),
            keywords: ["prezo", "pdf", "slide", "presentation", "スライド", "プレゼン", "発表", "資料"]
        ),
        MiniApp(
            id: "wisheep",
            name: "Wisheep",
            icon: .image("WisheepIcon"),
            keywords: ["wisheep", "wish", "ほしいもの", "欲しいもの", "ウィッシュ", "リスト", "買い物", "購入"]
        ),
        MiniApp(
            id: "go",
            name: "Go",
            icon: .image("GoIcon"),
            keywords: ["go", "timer", "countdown", "タイマー", "カウントダウン", "あと何分", "時刻", "出発", "歌詞"]
        ),
    ]

    static func app(_ id: String) -> MiniApp? {
        all.first { $0.id == id }
    }

    @ViewBuilder
    static func destination(for id: String) -> some View {
        switch id {
        case "flicul":
            FliculView()
        case "memp":
            MempView()
        case "sution":
            SutionView()
        case "kono":
            KonoView()
        case "prezo":
            PrezoView()
        case "wisheep":
            WisheepView()
        case "go":
            GoView()
        default:
            ContentUnavailableView("アプリが見つかりません", systemImage: "questionmark.app")
        }
    }
}

/// 角丸のアプリアイコン。SF Symbolのときは白黒反転する。
struct MiniAppIcon: View {
    let app: MiniApp
    var size: CGFloat = 60

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: size * 0.27, style: .continuous)
        switch app.icon {
        case .symbol(let name):
            shape
                .fill(Color.primary)
                .frame(width: size, height: size)
                .overlay {
                    Image(systemName: name)
                        .font(.system(size: size * 0.44, weight: .medium))
                        .foregroundStyle(Color(.systemBackground))
                }
        case .image(let name):
            Image(name)
                .resizable()
                .scaledToFill()
                .frame(width: size, height: size)
                .clipShape(shape)
                .overlay(shape.strokeBorder(Color.primary.opacity(0.12), lineWidth: 0.5))
        }
    }
}
