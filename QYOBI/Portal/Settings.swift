import SwiftUI
import UIKit

enum AppTheme: String, CaseIterable, Identifiable {
    case system
    case light
    case dark

    var id: String { rawValue }

    var title: String {
        switch self {
        case .system: "システム"
        case .light: "ライト"
        case .dark: "ダーク"
        }
    }

    var symbol: String {
        switch self {
        case .system: "circle.righthalf.fill"
        case .light: "sun.min.fill"
        case .dark: "moon.stars.fill"
        }
    }

    var style: UIUserInterfaceStyle {
        switch self {
        case .system: .unspecified
        case .light: .light
        case .dark: .dark
        }
    }

    static let storageKey = "app.theme"

    /// シートも含めて確実に切り替わるよう、ウィンドウごと上書きする。
    @MainActor
    func apply(animated: Bool) {
        for case let scene as UIWindowScene in UIApplication.shared.connectedScenes {
            for window in scene.windows {
                if animated {
                    UIView.transition(with: window, duration: 0.3, options: .transitionCrossDissolve) {
                        window.overrideUserInterfaceStyle = style
                    }
                } else {
                    window.overrideUserInterfaceStyle = style
                }
            }
        }
    }
}

/// 設定の保存キーと初期値。
enum PortalPrefs {
    /// ホームのグリッドの列の数（3〜5）
    static let columns = "home.columns"
    static let defaultColumns = 4
    /// ホームのアプリ名の表示
    static let showNames = "home.showNames"
}

/// ホーム右上の歯車から開く、QYOBI全体の設定。アプリごとの設定は各アプリの中に置く。
struct PortalSettingsView: View {
    @EnvironmentObject private var store: PortalStore
    @AppStorage(AppTheme.storageKey) private var theme: AppTheme = .system
    @AppStorage(PortalPrefs.columns) private var columns = PortalPrefs.defaultColumns
    @AppStorage(PortalPrefs.showNames) private var showNames = true
    @AppStorage(Haptics.storageKey) private var haptics = true
    @AppStorage(AppRouter.Keys.reopenLast) private var reopenLast = false
    @Environment(\.dismiss) private var dismiss

    @State private var confirmResetOrder = false
    @State private var confirmClearFavorites = false

    var body: some View {
        NavigationStack {
            Form {
                Section("テーマ") {
                    Picker("テーマ", selection: $theme) {
                        ForEach(AppTheme.allCases) { theme in
                            // セグメントでアイコンと文字を両方出すため、Textに画像を埋め込む
                            Text("\(Image(systemName: theme.symbol)) \(theme.title)").tag(theme)
                        }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                }

                Section("ホーム") {
                    Picker("列の数", selection: $columns) {
                        ForEach(3...5, id: \.self) { Text("\($0)列").tag($0) }
                    }
                    Toggle("アプリ名を表示", isOn: $showNames)
                    NavigationLink {
                        PortalVisibleAppsView()
                    } label: {
                        LabeledContent("表示するアプリ") {
                            Text("\(store.visibleApps.count) / \(store.orderedApps.count)")
                        }
                    }
                }

                Section("操作") {
                    Toggle("触覚フィードバック", isOn: $haptics)
                    Toggle("起動時に前回のアプリを開く", isOn: $reopenLast)
                }

                Section("その他") {
                    NavigationLink("リンク一覧") {
                        PortalLinksView()
                    }
                    Button("並び順をリセット", systemImage: "arrow.counterclockwise") {
                        confirmResetOrder = true
                    }
                    Button("お気に入りをすべて外す", systemImage: "star.slash") {
                        confirmClearFavorites = true
                    }
                    .disabled(store.favorites.isEmpty)
                    NavigationLink("このアプリについて") {
                        PortalAboutView()
                    }
                }
                .foregroundStyle(.primary)
            }
            .navigationTitle("設定")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("閉じる", systemImage: "xmark") { dismiss() }
                }
            }
            .confirmationDialog("並び順をリセットしますか？", isPresented: $confirmResetOrder, titleVisibility: .visible) {
                Button("リセット", role: .destructive) { withAnimation(.snappy) { store.resetOrder() } }
            } message: {
                Text("アプリの並びを、最初の順番に戻します。")
            }
            .confirmationDialog("お気に入りをすべて外しますか？", isPresented: $confirmClearFavorites, titleVisibility: .visible) {
                Button("すべて外す", role: .destructive) { withAnimation(.snappy) { store.clearFavorites() } }
            }
        }
    }
}

/// ホームと検索に出すアプリを選ぶ。隠したアプリはお気に入りからも外れ、リンクでは開ける。
private struct PortalVisibleAppsView: View {
    @EnvironmentObject private var store: PortalStore

    var body: some View {
        Form {
            Section {
                ForEach(store.orderedApps) { app in
                    Toggle(isOn: Binding(
                        get: { !store.isHidden(app.id) },
                        set: { store.setHidden(app.id, !$0) }
                    )) {
                        HStack(spacing: 12) {
                            MiniAppIcon(app: app, size: 32)
                            Text(app.name)
                        }
                    }
                }
            } footer: {
                Text("隠したアプリはホームと検索に出ません。お気に入りからも外れます。")
            }
        }
        .navigationTitle("表示するアプリ")
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// アプリを開くリンク（qyobi://）の一覧。タップでコピー。
private struct PortalLinksView: View {
    @EnvironmentObject private var store: PortalStore
    @State private var copied: String?

    var body: some View {
        Form {
            Section {
                row(title: "ホーム", link: "\(AppRouter.scheme)://", key: "home", icon: nil)
                ForEach(store.orderedApps) { app in
                    row(title: app.name, link: AppRouter.link(for: app.id).absoluteString, key: app.id, icon: app)
                }
            } footer: {
                Text("ショートカットなどから、このリンクでアプリを直接開けます。")
            }
        }
        .navigationTitle("リンク一覧")
        .navigationBarTitleDisplayMode(.inline)
        .qyobiHaptic(.success, trigger: copied)
    }

    private func row(title: String, link: String, key: String, icon: MiniApp?) -> some View {
        Button {
            UIPasteboard.general.string = link
            copied = key
            Task {
                try? await Task.sleep(for: .seconds(1.5))
                if copied == key { copied = nil }
            }
        } label: {
            HStack(spacing: 12) {
                if let icon {
                    MiniAppIcon(app: icon, size: 32)
                } else {
                    // ホームはQYOBIのアプリアイコン
                    let shape = RoundedRectangle(cornerRadius: 32 * 0.27, style: .continuous)
                    Image("QYOBIIcon")
                        .resizable()
                        .scaledToFill()
                        .frame(width: 32, height: 32)
                        .clipShape(shape)
                        .overlay(shape.strokeBorder(Color.primary.opacity(0.12), lineWidth: 0.5))
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .foregroundStyle(.primary)
                    Text(link)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Image(systemName: copied == key ? "checkmark" : "doc.on.doc")
                    .foregroundStyle(copied == key ? Color.primary : Color.secondary)
                    .contentTransition(.symbolEffect(.replace))
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// このアプリについて。
private struct PortalAboutView: View {
    private var version: String {
        let info = Bundle.main.infoDictionary
        let short = info?["CFBundleShortVersionString"] as? String ?? "-"
        let build = info?["CFBundleVersion"] as? String ?? "-"
        return "\(short) (\(build))"
    }

    var body: some View {
        Form {
            Section {
                LabeledContent("アプリ", value: "QYOBI")
                LabeledContent("バージョン", value: version)
            }
            Section {
                Text("電卓・メモ・サブスク・ToDoなどの小さなアプリを、1つにまとめたユーティリティです。")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
        }
        .navigationTitle("このアプリについて")
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// 各アプリの中から開く設定シートの共通の枠。
struct MiniAppSettingsSheet<Content: View>: View {
    let title: String
    @ViewBuilder var content: Content
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form { content }
                .navigationTitle(title)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .topBarLeading) {
                        Button("閉じる", systemImage: "xmark") { dismiss() }
                    }
                }
        }
        .presentationDetents([.medium, .large])
    }
}
