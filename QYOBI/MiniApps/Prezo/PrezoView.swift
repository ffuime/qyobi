import SwiftUI
import UniformTypeIdentifiers

/// Prezo：PDFを取り込んで、横画面のスライドとして再生する。
struct PrezoView: View {
    @StateObject private var store = PrezoStore()
    @State private var importing = false
    @State private var playing: PrezoDeck?
    @State private var renaming: PrezoDeck?
    @State private var newTitle = ""
    @State private var failedCount = 0
    @State private var showFailed = false

    var body: some View {
        Group {
            if store.decks.isEmpty {
                ContentUnavailableView {
                    Label("スライドがありません", systemImage: "play.rectangle")
                } description: {
                    Text("PDFを取り込むと、横画面のスライドとして再生できます。")
                } actions: {
                    Button("PDFを取り込む") { importing = true }
                        .buttonStyle(.borderedProminent)
                        .tint(.prezo)
                }
            } else {
                List {
                    ForEach(store.decks) { deck in
                        Button {
                            playing = deck
                        } label: {
                            PrezoRow(deck: deck, url: store.url(for: deck))
                        }
                        .tint(.primary)
                        .contextMenu {
                            Button {
                                playing = deck
                            } label: {
                                Label("再生", systemImage: "play.fill")
                            }
                            Button {
                                newTitle = deck.title
                                renaming = deck
                            } label: {
                                Label("名前を変更", systemImage: "pencil")
                            }
                            Button(role: .destructive) {
                                withAnimation { store.delete(deck.id) }
                            } label: {
                                PrezoDeleteLabel()
                            }
                        }
                        .swipeActions(edge: .trailing) {
                            Button(role: .destructive) {
                                withAnimation { store.delete(deck.id) }
                            } label: {
                                Label("削除", systemImage: "trash.fill")
                            }
                        }
                    }
                    .onMove { store.move(from: $0, to: $1) }
                }
            }
        }
        .navigationTitle("Prezo")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    importing = true
                } label: {
                    Image(systemName: "plus")
                }
                .accessibilityLabel("PDFを取り込む")
            }
        }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.pdf], allowsMultipleSelection: true) { result in
            guard case .success(let urls) = result else { return }
            let failed = withAnimation { store.importFiles(urls) }
            if failed > 0 {
                failedCount = failed
                showFailed = true
                Haptics.notify(.error)
            } else {
                Haptics.notify(.success)
            }
        }
        .fullScreenCover(item: $playing) { deck in
            PrezoPlayer(deck: deck, url: store.url(for: deck)) { page in
                store.setLastPage(page, for: deck.id)
            }
        }
        .alert("名前を変更", isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } })) {
            TextField("名前", text: $newTitle)
            Button("キャンセル", role: .cancel) { renaming = nil }
            Button("保存") {
                if let deck = renaming { store.rename(deck.id, to: newTitle) }
                renaming = nil
            }
        }
        .alert("取り込めないPDFがありました", isPresented: $showFailed) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("\(failedCount)件のファイルを読めませんでした。パスワード付きのPDFは取り込めません。")
        }
    }
}

struct PrezoDeleteLabel: View {
    var body: some View {
        Label {
            Text("削除")
        } icon: {
            Image(systemName: "trash.fill")
                .foregroundStyle(.red)
        }
        .foregroundStyle(.red)
        .tint(.red)
    }
}

/// 一覧の1行。1枚目の縮小画像と名前、枚数。
struct PrezoRow: View {
    let deck: PrezoDeck
    let url: URL
    @Environment(\.displayScale) private var scale
    @State private var thumbnail: UIImage?

    private static let thumbSize = CGSize(width: 96, height: 54)

    var body: some View {
        HStack(spacing: 14) {
            ZStack {
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(Color(.secondarySystemFill))
                if let thumbnail {
                    Image(uiImage: thumbnail)
                        .resizable()
                        .scaledToFit()
                }
            }
            .frame(width: Self.thumbSize.width, height: Self.thumbSize.height)
            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.12), lineWidth: 0.5)
            )

            VStack(alignment: .leading, spacing: 3) {
                Text(deck.title)
                    .font(.headline)
                    .lineLimit(2)
                Text(deck.lastPage > 0 ? "\(deck.pageCount)枚・\(deck.lastPage + 1)枚目から" : "\(deck.pageCount)枚")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 4)
        .contentShape(Rectangle())
        .task(id: url) {
            thumbnail = await PrezoRenderer(url: url).image(0, fitting: Self.thumbSize, scale: scale)
        }
    }
}
