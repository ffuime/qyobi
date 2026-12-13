import SwiftUI

enum MemoSettings {
    static let textKey = "memo.text"
    static let fontSizeKey = "memo.fontSize"
    static let sizes: [(title: String, value: Double)] = [("小", 15), ("中", 17), ("大", 21)]
}

/// ダミーアプリ：文字を書けるだけのメモ帳。
struct MemoView: View {
    @AppStorage(MemoSettings.textKey) private var text = ""
    @AppStorage(MemoSettings.fontSizeKey) private var fontSize = 17.0
    @FocusState private var isFocused: Bool
    @State private var showSettings = false

    var body: some View {
        TextEditor(text: $text)
            .font(.system(size: fontSize))
            .focused($isFocused)
            .scrollContentBackground(.hidden)
            .padding(.horizontal, 12)
            .overlay(alignment: .topLeading) {
                if text.isEmpty {
                    Text("ここに書く")
                        .font(.system(size: fontSize))
                        .foregroundStyle(.tertiary)
                        .padding(.horizontal, 17)
                        .padding(.vertical, 8)
                        .allowsHitTesting(false)
                }
            }
            .navigationTitle("メモ")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("メモの設定", systemImage: "gearshape") { showSettings = true }
                }
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("完了") { isFocused = false }
                }
            }
            .sheet(isPresented: $showSettings) {
                MemoSettingsView()
            }
    }
}

struct MemoSettingsView: View {
    @AppStorage(MemoSettings.fontSizeKey) private var fontSize = 17.0

    var body: some View {
        MiniAppSettingsSheet(title: "メモの設定") {
            Section("文字の大きさ") {
                Picker("文字の大きさ", selection: $fontSize) {
                    ForEach(MemoSettings.sizes, id: \.value) { size in
                        Text(size.title).tag(size.value)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
            }
        }
    }
}

/// ウィジェットタブ用：メモの先頭を表示する。
struct MemoWidget: View {
    @AppStorage(MemoSettings.textKey) private var text = ""

    var body: some View {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        Text(trimmed.isEmpty ? "まだ何も書かれていません" : trimmed)
            .font(.subheadline)
            .foregroundStyle(trimmed.isEmpty ? .secondary : .primary)
            .lineLimit(4)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}
