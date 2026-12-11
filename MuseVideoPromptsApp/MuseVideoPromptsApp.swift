import SwiftUI
import UIKit
import AVKit

@main
struct MuseVideoPromptsApp: App {
    var body: some Scene {
        WindowGroup {
            ContentView()
        }
    }
}

// MARK: - Model

struct PromptVia: Codable, Hashable {
    let name: String?
    let url: String?
}

struct PromptTextAlt: Codable, Hashable {
    let language: String?
    let text: String
}

struct PromptRef: Codable, Hashable {
    let label: String?
    let text: String
}

struct VideoPrompt: Codable, Identifiable, Hashable {
    let id: String
    let titleEn: String?
    let titleZh: String?
    let category: String?
    let categoryEn: String?
    let categoryZh: String?
    let language: String?
    let platform: String?
    let chars: Int?
    let seconds: Double?
    let aspect: String?
    let needsReference: Bool?
    let promptSource: String?
    let author: String?
    let authorUrl: String?
    let date: String?
    let via: PromptVia?
    let text: String
    let textAlt: [PromptTextAlt]?
    let refPrompts: [PromptRef]?
    let posterUrl: String?
    let videoUrl: String?
    let url: String?
    let page: String?
    let galleryUrl: String?

    enum CodingKeys: String, CodingKey {
        case id
        case titleEn = "title_en"
        case titleZh = "title_zh"
        case category
        case categoryEn = "category_en"
        case categoryZh = "category_zh"
        case language
        case platform
        case chars
        case seconds
        case aspect
        case needsReference = "needs_reference"
        case promptSource = "prompt_source"
        case author
        case authorUrl = "author_url"
        case date
        case via
        case text
        case textAlt = "text_alt"
        case refPrompts = "ref_prompts"
        case posterUrl = "poster_url"
        case videoUrl = "video_url"
        case url
        case page
        case galleryUrl = "gallery_url"
    }

    var displayTitle: String {
        if let t = titleZh, !t.isEmpty { return t }
        if let t = titleEn, !t.isEmpty { return t }
        return id
    }

    var categoryLabel: String? {
        if let zh = categoryZh, !zh.isEmpty { return zh }
        if let en = categoryEn, !en.isEmpty { return en }
        return category
    }

    var secondsLabel: String? {
        guard let s = seconds else { return nil }
        if s >= 60, s.truncatingRemainder(dividingBy: 60) == 0 {
            return "\(Int(s / 60)) min"
        }
        if s == floor(s) { return "\(Int(s)) s" }
        return String(format: "%.2f s", s)
    }

    var searchHaystack: String {
        var parts: [String] = [id, text]
        parts += [titleEn, titleZh, author, categoryEn, categoryZh, language, platform].compactMap { $0 }
        parts += (textAlt ?? []).map { $0.text }
        parts += (refPrompts ?? []).map { $0.text }
        return parts.joined(separator: " ").lowercased()
    }
}

struct PromptBlock: Identifiable {
    let id = UUID()
    let label: String
    let text: String
}

extension VideoPrompt {
    var blocks: [PromptBlock] {
        var result: [PromptBlock] = []
        let mainLabel = (textAlt?.isEmpty == false) ? "提示词 · \(language ?? "")" : "提示词"
        result.append(PromptBlock(label: mainLabel, text: text))
        for alt in textAlt ?? [] {
            result.append(PromptBlock(label: "提示词 · \(alt.language ?? "")", text: alt.text))
        }
        for ref in refPrompts ?? [] {
            result.append(PromptBlock(label: ref.label ?? "参考提示词", text: ref.text))
        }
        return result
    }
}

// MARK: - Store

@MainActor
final class PromptStore: ObservableObject {
    @Published var prompts: [VideoPrompt] = []
    @Published var isLoading = false
    @Published var errorMessage: String?
    @Published var lastUpdated: Date?

    private let remoteURLs: [URL] = [
        URL(string: "https://raw.githubusercontent.com/apimodels/muse-video-prompts/main/data/prompts.json")!,
        URL(string: "https://apimodels.github.io/muse-video-prompts/data/prompts.json")!
    ]

    private var cacheURL: URL {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        return dir.appendingPathComponent("prompts-cache.json")
    }

    func loadIfNeeded() async {
        if prompts.isEmpty, let cached = loadCache() {
            prompts = cached
        }
        await refresh()
    }

    func refresh() async {
        if isLoading { return }
        isLoading = true
        defer { isLoading = false }
        var lastError: Error?
        for url in remoteURLs {
            do {
                var request = URLRequest(url: url)
                request.cachePolicy = .reloadIgnoringLocalCacheData
                request.timeoutInterval = 30
                let (data, response) = try await URLSession.shared.data(for: request)
                if let http = response as? HTTPURLResponse, http.statusCode != 200 {
                    throw URLError(.badServerResponse)
                }
                let decoded = try JSONDecoder().decode([VideoPrompt].self, from: data)
                prompts = decoded
                errorMessage = nil
                lastUpdated = Date()
                saveCache(data)
                return
            } catch {
                lastError = error
            }
        }
        if prompts.isEmpty {
            errorMessage = "加载失败：\(lastError?.localizedDescription ?? "网络错误")。请检查网络后下拉重试。"
        }
    }

    private func loadCache() -> [VideoPrompt]? {
        guard let data = try? Data(contentsOf: cacheURL) else { return nil }
        return try? JSONDecoder().decode([VideoPrompt].self, from: data)
    }

    private func saveCache(_ data: Data) {
        let dir = cacheURL.deletingLastPathComponent()
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try? data.write(to: cacheURL, options: .atomic)
    }
}

// MARK: - Main view

struct ContentView: View {
    @StateObject private var store = PromptStore()
    @State private var query = ""
    @State private var selectedCategory: String? = nil
    @State private var favoritesOnly = false
    @State private var showAbout = false
    @State private var categoriesExpanded = false
    @AppStorage("favoriteIDs") private var favoriteIDsRaw = ""
    @AppStorage("appLanguage") private var appLanguage = "zh"
    @AppStorage("warmMode") private var warmMode = false
    @AppStorage("fontScale") private var fontScale = 1.0
    @AppStorage("searchHistory") private var searchHistoryRaw = ""
    @AppStorage("recentIDs") private var recentIDsRaw = ""
    @AppStorage("copyHistory") private var copyHistoryRaw = ""
    @State private var aspectFilter: String? = nil
    @State private var recentOnly = false
    @State private var sortMode = 0
    @State private var randomPrompt: VideoPrompt? = nil
    @State private var showSplash = true
    private var en: Bool { appLanguage == "en" }
    private func L(_ zh: String, _ enText: String) -> String { en ? enText : zh }

    private var favoriteIDs: Set<String> {
        Set(favoriteIDsRaw.split(separator: ",").map(String.init))
    }

    private func toggleFavorite(_ id: String) {
        var set = favoriteIDs
        if set.contains(id) { set.remove(id) } else { set.insert(id) }
        favoriteIDsRaw = set.sorted().joined(separator: ",")
    }

    private var categories: [(key: String, label: String, count: Int)] {
        var order: [String] = []
        var labels: [String: String] = [:]
        var counts: [String: Int] = [:]
        for p in store.prompts {
            guard let c = p.category else { continue }
            if counts[c] == nil { order.append(c); labels[c] = p.categoryLabel ?? c }
            counts[c, default: 0] += 1
        }
        return order.map { (key: $0, label: labels[$0] ?? $0, count: counts[$0] ?? 0) }
    }

    private var filtered: [VideoPrompt] {
        let q = query.trimmingCharacters(in: .whitespaces).lowercased()
        var list = store.prompts.filter { p in
            if let c = selectedCategory, p.category != c { return false }
            if let a = aspectFilter, p.aspect != a { return false }
            if favoritesOnly, !favoriteIDs.contains(p.id) { return false }
            if recentOnly, !recentIDsRaw.split(separator: ",").map(String.init).contains(p.id) { return false }
            if !q.isEmpty, !p.searchHaystack.contains(q) { return false }
            return true
        }
        if sortMode == 1 { list.sort { ($0.author ?? "") < ($1.author ?? "") } }
        if sortMode == 2 { list.sort { ($0.seconds ?? 0) < ($1.seconds ?? 0) } }
        return list
    }
    private func copyText(_ text: String) {
        UIPasteboard.general.string = text
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        var h = copyHistoryRaw.split(separator: "\n").map(String.init)
        h.insert(String(text.prefix(60)), at: 0)
        copyHistoryRaw = Array(h.prefix(20)).joined(separator: "\n")
    }

    var body: some View {
        NavigationStack {
            ZStack {
                background
                VStack(spacing: 0) {
                    categoryBar
                    content
                }
            }
            .navigationTitle(L("Muse 视频提示词", "Muse Video Prompts"))
            .navigationBarTitleDisplayMode(.inline)
            .searchable(text: $query, prompt: L("搜索", "Search"))
            .onSubmit(of: .search) { let q = query.trimmingCharacters(in: .whitespaces); if !q.isEmpty { var h = searchHistoryRaw.split(separator: ",").map(String.init).filter { $0 != q }; h.insert(q, at: 0); searchHistoryRaw = Array(h.prefix(10)).joined(separator: ",") } }
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button {
                        favoritesOnly.toggle()
                    } label: {
                        Image(systemName: favoritesOnly ? "star.fill" : "star")
                    }
                    .accessibilityLabel("只看收藏")
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    HStack(spacing: 14) {
                        Button { randomPrompt = store.prompts.randomElement() } label: { Image(systemName: "dice") }
                        Button { recentOnly.toggle() } label: { Image(systemName: recentOnly ? "clock.fill" : "clock") }
                        Menu {
                            Button(L("默认排序", "Default")) { sortMode = 0 }
                            Button(L("按作者", "By author")) { sortMode = 1 }
                            Button(L("按时长", "By duration")) { sortMode = 2 }
                            if favoritesOnly { Button(L("批量复制收藏", "Copy all favorites")) { copyText(filtered.map { $0.blocks.map(\.text).joined(separator: "\n") }.joined(separator: "\n\n---\n\n")) } }
                        } label: { Image(systemName: "arrow.up.arrow.down") }
                    Button {
                        showAbout = true
                    } label: {
                        Image(systemName: "info.circle")
                    }
                    .accessibilityLabel("关于")
                    }
                }
            }
            .sheet(item: $randomPrompt) { prompt in
                NavigationStack { PromptDetailView(prompt: prompt, isFavorite: favoriteIDs.contains(prompt.id), toggleFavorite: { toggleFavorite(prompt.id) }) }
            }
            .overlay { if warmMode { Color.orange.opacity(0.08).ignoresSafeArea().allowsHitTesting(false) } }
            .overlay { if showSplash { ZStack { Color.white.opacity(0.35).background(.ultraThinMaterial); Text("Muse").font(.largeTitle).fontWeight(.bold) }.ignoresSafeArea().transition(.opacity) } }
            .onAppear { DispatchQueue.main.asyncAfter(deadline: .now() + 0.7) { withAnimation { showSplash = false } } }
            .dynamicTypeSize(fontScale < 0.95 ? .small : (fontScale > 1.1 ? .xLarge : .large))
            .sheet(isPresented: $showAbout) {
                AboutView(count: store.prompts.count, lastUpdated: store.lastUpdated)
            }
            .task { await store.loadIfNeeded() }
            .refreshable { await store.refresh() }
        }
    }

    private var background: some View {
        LinearGradient(
            colors: [Color(red: 0.93, green: 0.95, blue: 1.0), Color(red: 0.98, green: 0.94, blue: 0.97)],
            startPoint: .topLeading, endPoint: .bottomTrailing
        )
        .ignoresSafeArea()
    }

    private var selectedCategoryLabel: String {
        guard let key = selectedCategory else { return "全部" }
        return categories.first(where: { $0.key == key })?.label ?? key
    }

    private var categoryBar: some View {
        VStack(spacing: 8) {
            Button {
                withAnimation(.easeInOut(duration: 0.22)) { categoriesExpanded.toggle() }
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "square.grid.2x2")
                        .font(.system(size: 12, weight: .semibold))
                    Text("\(L("分类", "Categories")) · \(selectedCategoryLabel)")
                        .font(.system(size: 13, weight: .semibold))
                        .lineLimit(1)
                    Text(en ? "\(filtered.count)" : "\(filtered.count) 条")
                        .font(.system(size: 11))
                        .foregroundColor(.secondary)
                    Spacer()
                    Image(systemName: categoriesExpanded ? "chevron.up" : "chevron.down")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundColor(.secondary)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(.ultraThinMaterial)
                .clipShape(Capsule())
                .overlay(Capsule().stroke(
                    LinearGradient(colors: [Color.white.opacity(0.9), Color.white.opacity(0.25)],
                                   startPoint: .topLeading, endPoint: .bottomTrailing),
                    lineWidth: 1))
                .shadow(color: Color.black.opacity(0.05), radius: 6, x: 0, y: 2)
            }
            .buttonStyle(.plain)

            if categoriesExpanded {
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 6),
                                    GridItem(.flexible(), spacing: 6),
                                    GridItem(.flexible(), spacing: 6)], spacing: 6) {
                    chip(label: "\(L("全部", "All")) \(store.prompts.count)", selected: selectedCategory == nil) {
                        selectedCategory = nil
                        withAnimation(.easeInOut(duration: 0.22)) { categoriesExpanded = false }
                    }
                    ForEach(categories, id: \.key) { cat in
                        chip(label: "\(cat.label) \(cat.count)", selected: selectedCategory == cat.key) {
                            selectedCategory = (selectedCategory == cat.key) ? nil : cat.key
                            withAnimation(.easeInOut(duration: 0.22)) { categoriesExpanded = false }
                        }
                    }
                }
                .padding(8)
                .background(.ultraThinMaterial)
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(
                    LinearGradient(colors: [Color.white.opacity(0.9), Color.white.opacity(0.25)],
                                   startPoint: .topLeading, endPoint: .bottomTrailing),
                    lineWidth: 1))
                .transition(.opacity.combined(with: .move(edge: .top)))
                HStack(spacing: 6) {
                    chip(label: L("全部比例", "All ratios"), selected: aspectFilter == nil) { aspectFilter = nil }
                    chip(label: "9:16", selected: aspectFilter == "9:16") { aspectFilter = "9:16" }
                    chip(label: "16:9", selected: aspectFilter == "16:9") { aspectFilter = "16:9" }
                    chip(label: "1:1", selected: aspectFilter == "1:1") { aspectFilter = "1:1" }
                }
                if !searchHistoryRaw.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            ForEach(searchHistoryRaw.split(separator: ",").map(String.init), id: \.self) { h in
                                chip(label: h, selected: query == h) { query = h }
                            }
                        }
                    }
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.top, 8)
        .padding(.bottom, 4)
    }

    private func chip(label: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(label)
                .font(.system(size: 12, weight: selected ? .semibold : .regular))
                .lineLimit(1)
                .frame(maxWidth: .infinity)
                .padding(.horizontal, 4)
                .padding(.vertical, 7)
                .background(selected ? Color.primary : Color.white.opacity(0.45))
                .foregroundColor(selected ? Color(UIColor.systemBackground) : .primary)
                .clipShape(Capsule())
                .overlay(Capsule().stroke(Color.white.opacity(0.75), lineWidth: 1))
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private var content: some View {
        if store.prompts.isEmpty, store.isLoading {
            VStack(spacing: 12) {
                ProgressView()
                Text("正在加载提示词库…").foregroundColor(.secondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if store.prompts.isEmpty, let err = store.errorMessage {
            VStack(spacing: 14) {
                Image(systemName: "wifi.exclamationmark").font(.largeTitle).foregroundColor(.secondary)
                Text(err).multilineTextAlignment(.center).foregroundColor(.secondary)
                Button("重新加载") { Task { await store.refresh() } }
                    .buttonStyle(.borderedProminent)
            }
            .padding(24)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if filtered.isEmpty {
            VStack(spacing: 10) {
                Image(systemName: "magnifyingglass").font(.largeTitle).foregroundColor(.secondary)
                Text(favoritesOnly ? "还没有收藏的提示词" : "没有匹配的提示词")
                    .foregroundColor(.secondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            ScrollView {
                if query.isEmpty, selectedCategory == nil, !favoritesOnly, let daily = store.prompts.isEmpty ? nil : store.prompts[Calendar.current.ordinality(of: .day, in: .year, for: Date())! % store.prompts.count] {
                    NavigationLink { PromptDetailView(prompt: daily, isFavorite: favoriteIDs.contains(daily.id), toggleFavorite: { toggleFavorite(daily.id) }) } label: {
                        HStack { Image(systemName: "sparkles"); Text("\(L("每日推荐", "Daily pick")) · \(daily.displayTitle)").lineLimit(1); Spacer(); Image(systemName: "chevron.right") }
                            .font(.system(size: 13, weight: .semibold)).padding(12).background(.ultraThinMaterial).cornerRadius(16)
                    }.buttonStyle(.plain).padding(.horizontal, 12).padding(.top, 4)
                }
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                    ForEach(filtered) { prompt in
                        NavigationLink {
                            PromptDetailView(
                                prompt: prompt,
                                isFavorite: favoriteIDs.contains(prompt.id),
                                toggleFavorite: { toggleFavorite(prompt.id) }
                            )
                        } label: {
                            PromptCard(prompt: prompt, isFavorite: favoriteIDs.contains(prompt.id))
                        }
                        .buttonStyle(.plain)
                        .contextMenu {
                            Button { copyText(prompt.blocks.map(\.text).joined(separator: "\n\n")) } label: { Label(L("复制全部", "Copy all"), systemImage: "doc.on.doc") }
                            Button { toggleFavorite(prompt.id) } label: { Label(L("收藏/取消", "Favorite"), systemImage: "star") }
                            if let a = prompt.author { Button { query = a } label: { Label(L("只看该作者", "This author"), systemImage: "person") } }
                            ShareLink(item: prompt.blocks.map(\.text).joined(separator: "\n\n")) { Label(L("分享", "Share"), systemImage: "square.and.arrow.up") }
                        }
                        .simultaneousGesture(TapGesture(count: 2).onEnded { toggleFavorite(prompt.id) })
                    }
                }
                .padding(.horizontal, 12)
                .padding(.top, 4)
                .padding(.bottom, 8)
                Text(L("数据来源于网络，来自网页版提示词库；本人只是开发了这个 IPA 包。", "Data from the web prompt library; I only built this IPA."))
                    .font(.footnote)
                    .foregroundColor(.secondary)
                    .padding(.horizontal, 16)
                    .padding(.bottom, 24)
            }
        }
    }
}

// MARK: - Card

struct PromptCard: View {
    let prompt: VideoPrompt
    let isFavorite: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ZStack(alignment: .topTrailing) {
                if let poster = prompt.posterUrl, let url = URL(string: poster) {
                    AsyncImage(url: url) { phase in
                        switch phase {
                        case .success(let image):
                            image.resizable().scaledToFill()
                        default:
                            Color.gray.opacity(0.15)
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .frame(height: 104)
                    .clipped()
                    .cornerRadius(12)
                } else {
                    RoundedRectangle(cornerRadius: 12)
                        .fill(Color.gray.opacity(0.15))
                        .frame(height: 104)
                        .overlay(
                            Image(systemName: "play.rectangle")
                                .font(.title3)
                                .foregroundColor(.secondary)
                        )
                }
                Image(systemName: "play.circle.fill").font(.system(size: 18)).foregroundColor(.white.opacity(0.9)).shadow(radius: 3).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading).padding(6)
                if isFavorite {
                    Image(systemName: "star.fill")
                        .font(.system(size: 11))
                        .foregroundColor(.orange)
                        .padding(6)
                        .background(.ultraThinMaterial)
                        .clipShape(Circle())
                        .overlay(Circle().stroke(Color.white.opacity(0.8), lineWidth: 1))
                        .padding(6)
                }
            }
            Text(prompt.displayTitle)
                .font(.system(size: 13, weight: .semibold))
                .foregroundColor(.primary)
                .lineLimit(2)
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
            HStack(spacing: 4) {
                if let chars = prompt.chars { tag("\(chars)字") }
                if let s = prompt.secondsLabel { tag(s) }
                if let a = prompt.aspect { tag(a) }
                Spacer(minLength: 0)
            }
            if let author = prompt.author {
                Text(author)
                    .font(.system(size: 10))
                    .foregroundColor(.secondary)
                    .lineLimit(1)
            }
        }
        .padding(8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.ultraThinMaterial)
        .cornerRadius(16)
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(
            LinearGradient(colors: [Color.white.opacity(0.95), Color.white.opacity(0.3), Color.white.opacity(0.6)],
                           startPoint: .topLeading, endPoint: .bottomTrailing),
            lineWidth: 1))
        .shadow(color: Color.black.opacity(0.07), radius: 8, x: 0, y: 3)
    }

    private func tag(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 10))
            .lineLimit(1)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(Color.white.opacity(0.45))
            .clipShape(Capsule())
            .overlay(Capsule().stroke(Color.white.opacity(0.7), lineWidth: 0.5))
            .foregroundColor(.secondary)
    }
}

// MARK: - Detail

struct PromptDetailView: View {
    let prompt: VideoPrompt
    let isFavorite: Bool
    let toggleFavorite: () -> Void
    @State private var copiedBlockID: UUID?
    @State private var player: AVPlayer?

    var body: some View {
        ZStack {
            LinearGradient(
                colors: [Color(red: 0.93, green: 0.95, blue: 1.0), Color(red: 0.98, green: 0.94, blue: 0.97)],
                startPoint: .topLeading, endPoint: .bottomTrailing
            )
            .ignoresSafeArea()

            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    header
                    Button {
                        UIPasteboard.general.string = prompt.blocks.map(\.text).joined(separator: "\n\n")
                        UINotificationFeedbackGenerator().notificationOccurred(.success)
                    } label: { Label("复制全部提示词", systemImage: "doc.on.doc.fill").frame(maxWidth: .infinity) }
                    .buttonStyle(.borderedProminent)
                    mediaSection
                    ForEach(prompt.blocks) { block in
                        blockView(block)
                    }
                    linksSection
                    Text("数据来源于网络，来自网页版提示词库；本人只是开发了这个 IPA 包，提示词归原作者 \(prompt.author ?? "") 所有。")
                        .font(.footnote)
                        .foregroundColor(.secondary)
                }
                .padding(16)
            }
        }
        .navigationTitle(prompt.id)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                Button(action: toggleFavorite) {
                    Image(systemName: isFavorite ? "star.fill" : "star")
                }
                .accessibilityLabel(isFavorite ? "取消收藏" : "收藏")
            }
        }
        .onAppear {
            var r = UserDefaults.standard.string(forKey: "recentIDs")?.split(separator: ",").map(String.init) ?? []
            r.removeAll { $0 == prompt.id }; r.insert(prompt.id, at: 0)
            UserDefaults.standard.set(Array(r.prefix(50)).joined(separator: ","), forKey: "recentIDs")
            if player == nil, let v = prompt.videoUrl, let url = URL(string: v) {
                player = AVPlayer(url: url)
            }
        }
        .onDisappear { player?.pause() }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(prompt.displayTitle).font(.title3).fontWeight(.semibold)
            if let en = prompt.titleEn, en != prompt.displayTitle {
                Text(en).font(.subheadline).foregroundColor(.secondary)
            }
            HStack(spacing: 6) {
                if let c = prompt.categoryLabel { tag(c) }
                if let l = prompt.language { tag(l) }
                if let s = prompt.secondsLabel { tag(s) }
                if let a = prompt.aspect { tag(a) }
                if prompt.needsReference == true { tag("需要参考图") }
                if prompt.promptSource == "reconstructed" { tag("反推提示词") }
            }
            HStack(spacing: 4) {
                if let author = prompt.author {
                    if let au = prompt.authorUrl, let url = URL(string: au) {
                        Link(author, destination: url)
                    } else {
                        Text(author)
                    }
                }
                if let date = prompt.date {
                    Text("· \(date)").foregroundColor(.secondary)
                }
                if let chars = prompt.chars {
                    Text("· \(chars) 字").foregroundColor(.secondary)
                }
            }
            .font(.footnote)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.ultraThinMaterial)
        .cornerRadius(18)
        .overlay(RoundedRectangle(cornerRadius: 18).stroke(Color.white.opacity(0.65), lineWidth: 1))
    }

    @ViewBuilder
    private var mediaSection: some View {
        if let player = player {
            VideoPlayer(player: player)
                .frame(height: 320)
                .cornerRadius(18)
        } else if let poster = prompt.posterUrl, let url = URL(string: poster) {
            AsyncImage(url: url) { phase in
                switch phase {
                case .success(let image):
                    image.resizable().scaledToFit()
                default:
                    Color.gray.opacity(0.15).frame(height: 200)
                }
            }
            .cornerRadius(18)
        }
    }

    private func blockView(_ block: PromptBlock) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(block.label).font(.subheadline).fontWeight(.semibold)
                Spacer()
                ShareLink(item: block.text) {
                    Image(systemName: "square.and.arrow.up")
                }
                Button {
                    UIPasteboard.general.string = block.text
                    copiedBlockID = block.id
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.4) {
                        if copiedBlockID == block.id { copiedBlockID = nil }
                    }
                } label: {
                    Label(copiedBlockID == block.id ? "已复制" : "复制",
                          systemImage: copiedBlockID == block.id ? "checkmark" : "doc.on.doc")
                        .font(.subheadline)
                }
                .buttonStyle(.borderedProminent)
            }
            Text(block.text)
                .font(.system(size: 14))
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(14)
        .background(.ultraThinMaterial)
        .cornerRadius(18)
        .overlay(RoundedRectangle(cornerRadius: 18).stroke(Color.white.opacity(0.65), lineWidth: 1))
    }

    private var linksSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("链接").font(.subheadline).fontWeight(.semibold)
            if let u = prompt.url, let url = URL(string: u) {
                Link("原帖 →", destination: url)
            }
            if let v = prompt.videoUrl, let url = URL(string: v) {
                Link("成片文件 →", destination: url)
            }
            if let page = prompt.page,
               let url = URL(string: "https://github.com/apimodels/muse-video-prompts/blob/main/\(page)") {
                Link("单页 →", destination: url)
            }
            if let g = prompt.galleryUrl, let url = URL(string: g) {
                Link("apimodels.app →", destination: url)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.ultraThinMaterial)
        .cornerRadius(18)
        .overlay(RoundedRectangle(cornerRadius: 18).stroke(Color.white.opacity(0.65), lineWidth: 1))
    }

    private func tag(_ text: String) -> some View {
        Text(text)
            .font(.caption2)
            .padding(.horizontal, 7)
            .padding(.vertical, 3)
            .background(Color.primary.opacity(0.07))
            .clipShape(Capsule())
            .foregroundColor(.secondary)
    }
}

// MARK: - About

struct AboutView: View {
    let count: Int
    let lastUpdated: Date?
    @Environment(\.dismiss) private var dismiss
    @AppStorage("appLanguage") private var appLanguage = "zh"
    @AppStorage("warmMode") private var warmMode = false
    @AppStorage("fontScale") private var fontScale = 1.0
    @AppStorage("copyHistory") private var copyHistoryRaw = ""

    var body: some View {
        NavigationStack {
            List {
                Section(appLanguage == "en" ? "Settings" : "设置") {
                    Picker(appLanguage == "en" ? "Language" : "语言", selection: $appLanguage) {
                        Text("中文").tag("zh")
                        Text("English").tag("en")
                    }
                    Toggle(appLanguage == "en" ? "Warm night mode" : "夜间护眼暖色", isOn: $warmMode)
                    HStack { Text(appLanguage == "en" ? "Font size" : "字体大小"); Slider(value: $fontScale, in: 0.85...1.3) }
                }
                if !copyHistoryRaw.isEmpty {
                    Section(appLanguage == "en" ? "Copy history" : "复制记录") {
                        ForEach(copyHistoryRaw.split(separator: "\n").map(String.init), id: \.self) { Text($0).font(.footnote).lineLimit(1) }
                    }
                }
                Section("提示词库") {
                    LabeledContent("当前条数", value: "\(count)")
                    if let d = lastUpdated {
                        LabeledContent("最近更新", value: d.formatted(date: .abbreviated, time: .shortened))
                    }
                }
                Section("来源与版权") {
                    Text("本 App 的提示词数据来源于网络，来自网页版 Muse Video 提示词库（apimodels.github.io/muse-video-prompts），为创作者在 X 上公开发布的 Muse Video 提示词合集。本人只是把这个网页做成了 iOS IPA 包，方便在手机上搜索、分类、收藏和一键复制提示词；提示词内容本身归原作者所有。")
                        .font(.footnote).foregroundColor(.secondary)
                    Link("数据来源网页版", destination: URL(string: "https://apimodels.github.io/muse-video-prompts/")!)
                    Link("我的开源地址", destination: URL(string: "https://github.com/kissChenSiHan/MuseVideoPrompts")!)
                }
                Section("版本") {
                    LabeledContent("版本", value: "1.0 (1)")
                }
            }
            .navigationTitle("关于")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("完成") { dismiss() }
                }
            }
        }
    }
}
