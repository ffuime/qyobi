import SwiftUI
import UIKit

/// 人気のサービス1件分。価格は日本の料金（作成時点のもの。追加したあとで直せる）。
struct SutionService: Identifiable, Hashable {
    let name: String
    let price: Int
    var cycle: SutionCycle = .monthly
    let genre: String
    /// App Storeでアイコンを探すときの語。nil ならSF Symbolを使う。
    var appTerm: String?
    var symbol = "app.fill"

    var id: String { "\(name)-\(price)-\(cycle.label)" }
}

/// 人気のサービス一覧（カテゴリごと）
enum SutionCatalog {
    static let services: [SutionService] = [
        // 音楽
        SutionService(name: "Apple Music", price: 1_080, genre: "音楽", appTerm: "Apple Music"),
        SutionService(name: "Spotify Premium", price: 1_080, genre: "音楽", appTerm: "Spotify"),
        SutionService(name: "YouTube Music Premium", price: 1_080, genre: "音楽", appTerm: "YouTube Music"),
        SutionService(name: "Amazon Music Unlimited", price: 1_080, genre: "音楽", appTerm: "Amazon Music"),
        SutionService(name: "LINE MUSIC", price: 1_080, genre: "音楽", appTerm: "LINE MUSIC"),
        // 動画
        SutionService(name: "YouTube Premium", price: 1_280, genre: "動画", appTerm: "YouTube"),
        SutionService(name: "Netflix スタンダード", price: 1_590, genre: "動画", appTerm: "Netflix"),
        SutionService(name: "Netflix 広告つきスタンダード", price: 890, genre: "動画", appTerm: "Netflix"),
        SutionService(name: "Netflix プレミアム", price: 2_290, genre: "動画", appTerm: "Netflix"),
        SutionService(name: "Amazon プライム", price: 600, genre: "動画", appTerm: "Amazon Prime Video"),
        SutionService(name: "Amazon プライム（年額）", price: 5_900, cycle: .yearly, genre: "動画", appTerm: "Amazon Prime Video"),
        SutionService(name: "Disney+ スタンダード", price: 1_140, genre: "動画", appTerm: "Disney+"),
        SutionService(name: "U-NEXT", price: 2_189, genre: "動画", appTerm: "U-NEXT"),
        SutionService(name: "Hulu", price: 1_026, genre: "動画", appTerm: "Hulu"),
        SutionService(name: "DAZN", price: 4_200, genre: "動画", appTerm: "DAZN"),
        SutionService(name: "ABEMAプレミアム", price: 1_080, genre: "動画", appTerm: "ABEMA"),
        SutionService(name: "Apple TV+", price: 900, genre: "動画", appTerm: "Apple TV"),
        // AI
        SutionService(name: "ChatGPT Plus", price: 3_000, genre: "AI", appTerm: "ChatGPT"),
        SutionService(name: "Claude Pro", price: 3_000, genre: "AI", appTerm: "Claude by Anthropic"),
        SutionService(name: "Google AI Pro", price: 2_900, genre: "AI", appTerm: "Google Gemini"),
        SutionService(name: "Perplexity Pro", price: 3_000, genre: "AI", appTerm: "Perplexity"),
        // クラウド
        SutionService(name: "iCloud+ 50GB", price: 150, genre: "クラウド", symbol: "icloud.fill"),
        SutionService(name: "iCloud+ 200GB", price: 450, genre: "クラウド", symbol: "icloud.fill"),
        SutionService(name: "iCloud+ 2TB", price: 1_500, genre: "クラウド", symbol: "icloud.fill"),
        SutionService(name: "Google One 100GB", price: 250, genre: "クラウド", appTerm: "Google One"),
        SutionService(name: "Dropbox Plus", price: 1_500, genre: "クラウド", appTerm: "Dropbox"),
        SutionService(name: "Apple One 個人", price: 1_200, genre: "クラウド", symbol: "apple.logo"),
        // ゲーム
        SutionService(name: "Nintendo Switch Online", price: 306, genre: "ゲーム", appTerm: "Nintendo Switch Online"),
        SutionService(name: "Nintendo Switch Online（年額）", price: 2_400, cycle: .yearly, genre: "ゲーム", appTerm: "Nintendo Switch Online"),
        SutionService(name: "PlayStation Plus エッセンシャル", price: 850, genre: "ゲーム", appTerm: "PlayStation App"),
        SutionService(name: "Xbox Game Pass Ultimate", price: 1_450, genre: "ゲーム", appTerm: "Xbox"),
        SutionService(name: "Apple Arcade", price: 600, genre: "ゲーム", symbol: "gamecontroller.fill"),
        // ニュース
        SutionService(name: "日経電子版", price: 4_277, genre: "ニュース", appTerm: "日本経済新聞 電子版"),
        SutionService(name: "朝日新聞デジタル ベーシック", price: 980, genre: "ニュース", appTerm: "朝日新聞デジタル"),
        SutionService(name: "dマガジン", price: 580, genre: "ニュース", appTerm: "dマガジン"),
        SutionService(name: "NewsPicks プレミアム", price: 1_700, genre: "ニュース", appTerm: "NewsPicks"),
        // 仕事
        SutionService(name: "Microsoft 365 Personal", price: 2_130, genre: "仕事", appTerm: "Microsoft 365 Copilot"),
        SutionService(name: "Microsoft 365 Personal（年額）", price: 21_300, cycle: .yearly, genre: "仕事", appTerm: "Microsoft 365 Copilot"),
        SutionService(name: "Adobe Creative Cloud Pro", price: 9_080, genre: "仕事", appTerm: "Adobe Creative Cloud"),
        SutionService(name: "Canva Pro", price: 1_180, genre: "仕事", appTerm: "Canva"),
        SutionService(name: "Notion プラス", price: 1_650, genre: "仕事", appTerm: "Notion"),
    ]

    static var byGenre: [(genre: String, services: [SutionService])] {
        let genres = SutionStore.defaultGenres
        return genres.compactMap { genre in
            let items = services.filter { $0.genre == genre }
            return items.isEmpty ? nil : (genre, items)
        }
    }
}

/// App Storeの検索（iTunes Search API）でアプリのアイコンを探す。
enum SutionAppStore {
    struct App: Identifiable, Hashable, Decodable {
        let trackId: Int
        let trackName: String
        let artworkUrl512: URL?
        let artworkUrl100: URL?

        var id: Int { trackId }
        var artwork: URL? { artworkUrl512 ?? artworkUrl100 }
    }

    private struct Response: Decodable {
        let results: [App]
    }

    private static var cache: [String: [App]] = [:]

    static func search(_ term: String, limit: Int = 20) async -> [App] {
        let key = "\(term)#\(limit)"
        if let cached = await MainActor.run(body: { cache[key] }) { return cached }
        var components = URLComponents(string: "https://itunes.apple.com/search")!
        components.queryItems = [
            URLQueryItem(name: "term", value: term),
            URLQueryItem(name: "country", value: "jp"),
            URLQueryItem(name: "entity", value: "software"),
            URLQueryItem(name: "limit", value: String(limit)),
        ]
        guard let url = components.url,
              let (data, _) = try? await URLSession.shared.data(from: url),
              let response = try? JSONDecoder().decode(Response.self, from: data) else { return [] }
        await MainActor.run { cache[key] = response.results }
        return response.results
    }

    /// 画像を取ってきてアプリ内に保存し、ファイル名を返す
    static func download(_ url: URL) async -> String? {
        guard let (data, _) = try? await URLSession.shared.data(from: url),
              let image = UIImage(data: data) else { return nil }
        return await MainActor.run { SutionStore.shared.storeIcon(image) }
    }
}
