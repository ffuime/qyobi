import SwiftUI

/// QYOBIに入っている小さなアプリ1つ分の情報。
struct MiniApp: Identifiable, Hashable {
    let id: String
    let name: String
    let symbol: String
    let keywords: [String]
}

/// アプリを増やすときはここに1件足し、`destination(for:)` と `widget(for:)` に画面を追加する。
/// `id` はディープリンク（qyobi://<id>）にも使われる。
enum MiniAppRegistry {
    static let all: [MiniApp] = [
        MiniApp(id: "memo", name: "メモ", symbol: "note.text", keywords: ["memo", "note", "めも"]),
        MiniApp(id: "calendar", name: "カレンダー", symbol: "calendar", keywords: ["calendar", "かれんだー", "日付"]),
    ]

    static func app(_ id: String) -> MiniApp? {
        all.first { $0.id == id }
    }

    @ViewBuilder
    static func destination(for id: String) -> some View {
        switch id {
        case "memo":
            MemoView()
        case "calendar":
            CalendarMonthView()
        default:
            ContentUnavailableView("アプリが見つかりません", systemImage: "questionmark.app")
        }
    }

    /// ウィジェットタブに出す要約。
    @ViewBuilder
    static func widget(for id: String) -> some View {
        switch id {
        case "memo":
            MemoWidget()
        case "calendar":
            CalendarWidget()
        default:
            EmptyView()
        }
    }
}

/// 白黒反転する角丸アイコン。
struct MiniAppIcon: View {
    let app: MiniApp
    var size: CGFloat = 60

    var body: some View {
        RoundedRectangle(cornerRadius: size * 0.27, style: .continuous)
            .fill(Color.primary)
            .frame(width: size, height: size)
            .overlay {
                Image(systemName: app.symbol)
                    .font(.system(size: size * 0.44, weight: .medium))
                    .foregroundStyle(Color(.systemBackground))
            }
    }
}
