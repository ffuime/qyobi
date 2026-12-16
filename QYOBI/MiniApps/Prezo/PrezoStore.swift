import SwiftUI
import PDFKit

extension Color {
    /// Prezoのブランドカラー #6A5AE0
    static let prezo = Color(red: 106 / 255, green: 90 / 255, blue: 224 / 255)
}

/// 取り込んだPDF 1つ分。ファイルは Documents/Prezo/<fileName> にコピーして持つ。
struct PrezoDeck: Identifiable, Codable, Hashable {
    var id = UUID()
    var title: String
    var fileName: String
    var pageCount: Int
    var addedAt = Date()
    /// 前回閉じたときのページ（次はここから再生する）
    var lastPage = 0

    init(title: String, fileName: String, pageCount: Int) {
        self.title = title
        self.fileName = fileName
        self.pageCount = pageCount
    }

    // 項目を足しても古いデータを読めるように decodeIfPresent で読む
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        title = try c.decodeIfPresent(String.self, forKey: .title) ?? "スライド"
        fileName = try c.decode(String.self, forKey: .fileName)
        pageCount = try c.decodeIfPresent(Int.self, forKey: .pageCount) ?? 1
        addedAt = try c.decodeIfPresent(Date.self, forKey: .addedAt) ?? Date()
        lastPage = try c.decodeIfPresent(Int.self, forKey: .lastPage) ?? 0
    }
}

@MainActor
final class PrezoStore: ObservableObject {
    @Published private(set) var decks: [PrezoDeck] = []

    static let folder: URL = {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let url = docs.appendingPathComponent("Prezo", isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }()

    private var indexURL: URL { Self.folder.appendingPathComponent("decks.json") }

    init() {
        if let data = try? Data(contentsOf: indexURL),
           let saved = try? JSONDecoder().decode([PrezoDeck].self, from: data) {
            decks = saved.filter { FileManager.default.fileExists(atPath: url(for: $0).path) }
        }
    }

    func url(for deck: PrezoDeck) -> URL {
        Self.folder.appendingPathComponent(deck.fileName)
    }

    /// ファイルアプリから選んだPDFをコピーして取り込む。読めなかった数を返す。
    func importFiles(_ urls: [URL]) -> Int {
        var failed = 0
        for source in urls {
            let access = source.startAccessingSecurityScopedResource()
            defer { if access { source.stopAccessingSecurityScopedResource() } }

            let fileName = UUID().uuidString + ".pdf"
            let dest = Self.folder.appendingPathComponent(fileName)
            do {
                try FileManager.default.copyItem(at: source, to: dest)
            } catch {
                failed += 1
                continue
            }
            guard let document = PDFDocument(url: dest), !document.isLocked, document.pageCount > 0 else {
                try? FileManager.default.removeItem(at: dest)
                failed += 1
                continue
            }
            let title = source.deletingPathExtension().lastPathComponent
            decks.insert(PrezoDeck(title: title, fileName: fileName, pageCount: document.pageCount), at: 0)
        }
        save()
        return failed
    }

    func rename(_ id: UUID, to title: String) {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let i = decks.firstIndex(where: { $0.id == id }) else { return }
        decks[i].title = trimmed
        save()
    }

    func setLastPage(_ page: Int, for id: UUID) {
        guard let i = decks.firstIndex(where: { $0.id == id }) else { return }
        decks[i].lastPage = page
        save()
    }

    func delete(_ id: UUID) {
        guard let i = decks.firstIndex(where: { $0.id == id }) else { return }
        try? FileManager.default.removeItem(at: url(for: decks[i]))
        decks.remove(at: i)
        save()
    }

    func move(from source: IndexSet, to destination: Int) {
        decks.move(fromOffsets: source, toOffset: destination)
        save()
    }

    private func save() {
        if let data = try? JSONEncoder().encode(decks) {
            try? data.write(to: indexURL, options: .atomic)
        }
    }
}

/// PDFのページを画像にする。1つのPDFを順番に描くので actor にしている。
actor PrezoRenderer {
    private let document: PDFDocument?
    private var cache: [String: UIImage] = [:]
    private var order: [String] = []

    init(url: URL) {
        document = PDFDocument(url: url)
    }

    var pageCount: Int { document?.pageCount ?? 0 }

    /// `size`（ポイント）に収まる大きさで描く。
    func image(_ index: Int, fitting size: CGSize, scale: CGFloat) -> UIImage? {
        guard size.width > 1, size.height > 1 else { return nil }
        let key = "\(index)-\(Int(size.width))x\(Int(size.height))"
        if let hit = cache[key] { return hit }
        guard let page = document?.page(at: index) else { return nil }

        let box = page.bounds(for: .cropBox)
        let quarter = (page.rotation / 90) % 2 != 0
        let pageSize = quarter ? CGSize(width: box.height, height: box.width) : box.size
        guard pageSize.width > 0, pageSize.height > 0 else { return nil }
        let fit = min(size.width / pageSize.width, size.height / pageSize.height)
        let target = CGSize(width: floor(pageSize.width * fit), height: floor(pageSize.height * fit))

        let format = UIGraphicsImageRendererFormat()
        format.scale = min(scale, 3)
        format.opaque = true
        let image = UIGraphicsImageRenderer(size: target, format: format).image { ctx in
            UIColor.white.setFill()
            ctx.fill(CGRect(origin: .zero, size: target))
            let cg = ctx.cgContext
            cg.translateBy(x: 0, y: target.height)
            cg.scaleBy(x: fit, y: -fit)
            page.draw(with: .cropBox, to: cg)
        }

        cache[key] = image
        order.append(key)
        if order.count > 16 {
            cache[order.removeFirst()] = nil
        }
        return image
    }
}
