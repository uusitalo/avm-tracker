import SwiftUI

/// (1.30.0) New products from the ARM shop (Airsoft Rental Matriarkka, verkkokauppa.matriarkka.fi) as a small
/// "NEW" pop-up on AVM Live – the same idea as AVM Swift's product notification. The TV finds them by itself:
/// it reads the shop's public product sitemap (the shop's robots.txt allows it) every 6 hours, and every product
/// it has not seen before is read (name, price, picture) and shown in turns, one every 3 minutes for 8 seconds.
/// The first look only remembers the list, and shows the few most recently changed products so there is something.
/// Products stay in the turn for 30 days. Always on (1.30.1: the setting was taken away).
@MainActor
final class ShopAds: ObservableObject {
    static let shared = ShopAds()

    struct Product: Codable, Equatable, Identifiable {
        var url: String
        var name: String
        var price: String
        var image: String
        var found: Double       // when the TV found it
        var id: String { url }
    }

    static let enabledKey = "shopAdsOn"
    static var enabled: Bool { true }     // (1.30.1) always on – no setting

    static let site = "https://verkkokauppa.matriarkka.fi"
    static let sitemap = site + "/fi-sitemap-products.xml"
    static let host = "verkkokauppa.matriarkka.fi"
    static let every: TimeInterval = 180         // a pop-up every 3 minutes
    static let shows: TimeInterval = 8           // for 8 seconds
    static let keepDays = 30.0

    @Published private(set) var products: [Product] = []
    @Published var showing: Product?

    private var known: Set<String> = []
    private var lastCheck: Date?
    private var next = 0
    private var popTimer: Timer?
    private var checkTimer: Timer?

    private let stateKey = "shopAdsState"
    private struct State: Codable { var known: [String] = []; var products: [Product] = []; var last: Double = 0 }

    private init() {
        if let d = UserDefaults.standard.data(forKey: stateKey), let s = try? JSONDecoder().decode(State.self, from: d) {
            known = Set(s.known); products = s.products; lastCheck = s.last > 0 ? Date(timeIntervalSince1970: s.last) : nil
        }
        dropOld()
    }

    private func save() {
        let s = State(known: Array(known), products: products, last: lastCheck?.timeIntervalSince1970 ?? 0)
        if let d = try? JSONEncoder().encode(s) { UserDefaults.standard.set(d, forKey: stateKey) }
    }

    private func dropOld() {
        let cut = Date().timeIntervalSince1970 - Self.keepDays * 86400
        products.removeAll { $0.found < cut }
    }

    /// While the live view is on screen.
    func start() {
        stop()
        guard Self.enabled else { return }
        if lastCheck.map({ Date().timeIntervalSince($0) > 6 * 3600 }) ?? true { Task { await check() } }
        checkTimer = Timer.scheduledTimer(withTimeInterval: 6 * 3600, repeats: true) { [weak self] _ in
            Task { @MainActor in await self?.check() }
        }
        // the first pop-up after a minute, then every 3 minutes
        popTimer = Timer.scheduledTimer(withTimeInterval: Self.every, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.pop() }
        }
        popTimer?.fireDate = Date().addingTimeInterval(60)
    }

    func stop() {
        popTimer?.invalidate(); popTimer = nil
        checkTimer?.invalidate(); checkTimer = nil
        showing = nil
    }

    private func pop() {
        guard Self.enabled, !products.isEmpty else { return }
        let p = products[next % products.count]
        next += 1
        withAnimation(.spring(duration: 0.6)) { showing = p }
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.shows) { [weak self] in
            guard self?.showing == p else { return }
            withAnimation(.easeIn(duration: 0.5)) { self?.showing = nil }
        }
    }

    // MARK: asking the shop

    func check() async {
        guard let page = try? await Self.text(Self.sitemap) else { return }
        // pairs of <loc> and <lastmod>
        let pairs = Self.pairs(page).filter { $0.url.contains("/tuote/") }
        guard !pairs.isEmpty else { return }
        let first = known.isEmpty
        var fresh: [String]
        if first {
            // the first look: remember everything, and show the five most recently changed
            fresh = pairs.sorted { $0.mod > $1.mod }.prefix(5).map(\.url)
        } else {
            fresh = pairs.map(\.url).filter { !known.contains($0) }
        }
        known.formUnion(pairs.map(\.url))
        for u in fresh.prefix(15) where !products.contains(where: { $0.url == u }) {
            if let p = try? await Self.read(u) { products.insert(p, at: 0) }
            try? await Task.sleep(nanoseconds: 500_000_000)
        }
        dropOld()
        lastCheck = Date()
        save()
    }

    private static func get(_ url: String) async throws -> Data {
        guard let u = URL(string: url) else { throw URLError(.badURL) }
        var r = URLRequest(url: u, timeoutInterval: 30)
        r.setValue("AVM-Live/1 (Apple TV)", forHTTPHeaderField: "User-Agent")
        let (data, resp) = try await URLSession.shared.data(for: r)
        if let h = resp as? HTTPURLResponse, h.statusCode >= 400 { throw URLError(.badServerResponse) }
        return data
    }
    private static func text(_ url: String) async throws -> String { String(decoding: try await get(url), as: UTF8.self) }

    private static func found(_ pattern: String, in s: String) -> [String] {
        guard let re = try? NSRegularExpression(pattern: pattern) else { return [] }
        let ns = s as NSString
        return re.matches(in: s, range: NSRange(location: 0, length: ns.length)).compactMap { $0.numberOfRanges > 1 ? ns.substring(with: $0.range(at: 1)) : nil }
    }

    private static func pairs(_ xml: String) -> [(url: String, mod: String)] {
        guard let re = try? NSRegularExpression(pattern: "<loc>\\s*([^<\\s]+)\\s*</loc>\\s*(?:<lastmod>\\s*([^<\\s]+)\\s*</lastmod>)?") else { return [] }
        let ns = xml as NSString
        return re.matches(in: xml, range: NSRange(location: 0, length: ns.length)).map { m in
            let url = ns.substring(with: m.range(at: 1))
            let mod = m.range(at: 2).location == NSNotFound ? "" : ns.substring(with: m.range(at: 2))
            return (url, mod)
        }
    }

    private static func decode(_ s: String) -> String {
        var o = s
        for (a, b) in [("&amp;", "&"), ("&quot;", "\""), ("&#39;", "'"), ("&#x27;", "'"), ("&lt;", "<"), ("&gt;", ">"), ("&nbsp;", " "), ("&apos;", "'")] {
            o = o.replacingOccurrences(of: a, with: b)
        }
        return o
    }

    /// Name, picture and price from the product page (as AVM Swift's ShopWatch reads them).
    private static func read(_ url: String) async throws -> Product? {
        let html = try await text(url)
        func meta(_ prop: String) -> String { found("<meta property=\"" + prop + "\" content=\"([^\"]*)\"", in: html).first.map(decode) ?? "" }
        var name = meta("og:title")
        if name.isEmpty || name == "Virhe" { return nil }
        if let r = name.range(of: " / ", options: .backwards), name.distance(from: name.startIndex, to: r.lowerBound) > 10 {
            name = String(name[..<r.lowerBound])
        }
        var img = meta("og:image")
        if let q = img.firstIndex(of: "?") { img = String(img[..<q]) }
        if img.hasPrefix("http://") { img = "https://" + String(img.dropFirst(7)) }
        if img.lowercased().contains("logo") { img = "" }
        var price = ""
        if let g = found("\"price\"\\s*:\\s*\"?([0-9]+(?:[.,][0-9]+)?)", in: html).first,
           let v = Double(g.replacingOccurrences(of: ",", with: ".")) {
            price = String(format: "%.2f", v).replacingOccurrences(of: ".", with: ",") + " €"
        }
        return Product(url: url, name: name.trimmingCharacters(in: .whitespaces), price: price, image: img,
                       found: Date().timeIntervalSince1970)
    }
}

/// The pop-up: a glass card in the lower-left corner – the product photo, NEW AT ARM, the name and the price.
struct ShopAdToast: View {
    let p: ShopAds.Product
    static let turquoise = Color(red: 64 / 255, green: 201 / 255, blue: 196 / 255)

    var body: some View {
        HStack(spacing: 18) {
            ZStack {
                RoundedRectangle(cornerRadius: 16, style: .continuous).fill(.white)
                AsyncImage(url: URL(string: p.image)) { img in
                    img.resizable().scaledToFit().padding(8)
                } placeholder: {
                    Image(systemName: "shippingbox.fill").font(.system(size: 40)).foregroundStyle(Self.turquoise)
                }
            }
            .frame(width: 128, height: 128)
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 8) {
                    Image(systemName: "bell.badge.fill").font(.system(size: 15))
                    Text("NEW AT ARM").font(.system(size: 15, weight: .heavy, design: .rounded)).tracking(1.2)
                }
                .foregroundStyle(Self.turquoise)
                Text(p.name).font(.system(size: 22, weight: .semibold)).lineLimit(2).fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 12) {
                    if !p.price.isEmpty {
                        Text(p.price).font(.system(size: 24, weight: .bold, design: .rounded)).monospacedDigit()
                    }
                    Text(ShopAds.host).font(.system(size: 14)).foregroundStyle(.secondary).lineLimit(1)
                }
            }
            .frame(maxWidth: 380, alignment: .leading)
        }
        .padding(16)
        .liveGlass(RoundedRectangle(cornerRadius: 26, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 26, style: .continuous).stroke(Self.turquoise.opacity(0.6), lineWidth: 2))
        .shadow(color: .black.opacity(0.4), radius: 20, y: 8)
    }
}
