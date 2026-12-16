import SwiftUI
import UIKit

struct ContentView: View {
    var body: some View {
        TabView {
            ParseView()
                .tabItem { Label("解析", systemImage: "link") }
            HistoryView()
                .tabItem { Label("历史", systemImage: "clock.arrow.circlepath") }
            SettingsView()
                .tabItem { Label("设置", systemImage: "gearshape") }
        }
    }
}

// MARK: - 解析页

struct ParseView: View {
    @AppStorage("customAppName") private var customAppName = ""
    @State private var input = ""
    @State private var isParsing = false
    @State private var result: ParsedWork?
    @State private var errorMessage: String?
    @State private var statusMessage: String?
    @State private var clipboardHasLink = false
    @State private var savingIndex: Int?
    @State private var isSavingAll = false
    @State private var isSavingVideo = false
    @FocusState private var inputFocused: Bool

    private var appTitle: String {
        customAppName.trimmingCharacters(in: .whitespaces).isEmpty ? "去水印" : customAppName
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text("粘贴分享链接，下载无水印原图和原视频")
                        .font(.body)
                        .foregroundStyle(.secondary)

                    if clipboardHasLink {
                        Button {
                            if let text = UIPasteboard.general.string {
                                input = text
                            }
                            clipboardHasLink = false
                        } label: {
                            HStack {
                                Image(systemName: "doc.on.clipboard")
                                Text("检测到剪贴板里有内容，点这里填入")
                                    .font(.subheadline)
                                Spacer()
                            }
                            .padding(12)
                            .frame(maxWidth: .infinity, minHeight: 48)
                            .background(.ultraThinMaterial)
                            .overlay(RoundedRectangle(cornerRadius: 16).stroke(Color.white.opacity(0.35), lineWidth: 1))
                            .clipShape(RoundedRectangle(cornerRadius: 16))
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(PressFeedbackStyle())
                    }

                    TextEditor(text: $input)
                        .frame(minHeight: 96)
                        .padding(8)
                        .background(.ultraThinMaterial)
                        .overlay(RoundedRectangle(cornerRadius: 16).stroke(Color.white.opacity(0.3), lineWidth: 1))
                        .clipShape(RoundedRectangle(cornerRadius: 16))
                        .focused($inputFocused)
                        .overlay(alignment: .topLeading) {
                            if input.isEmpty {
                                Text("把复制的整段分享文案粘贴到这里")
                                    .foregroundStyle(.secondary)
                                    .padding(.horizontal, 14)
                                    .padding(.vertical, 16)
                                    .allowsHitTesting(false)
                            }
                        }

                    HStack(spacing: 12) {
                        Button {
                            if let text = UIPasteboard.general.string {
                                input = text
                            }
                        } label: {
                            Label("粘贴", systemImage: "doc.on.clipboard")
                                .frame(maxWidth: .infinity, minHeight: 52)
                                .background(.ultraThinMaterial)
                                .overlay(Capsule().stroke(Color.white.opacity(0.35), lineWidth: 1))
                                .clipShape(Capsule())
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(PressFeedbackStyle())

                        Button {
                            input = ""
                            result = nil
                            errorMessage = nil
                            statusMessage = nil
                        } label: {
                            Label("清空", systemImage: "trash")
                                .frame(maxWidth: .infinity, minHeight: 52)
                                .background(.ultraThinMaterial)
                                .overlay(Capsule().stroke(Color.white.opacity(0.35), lineWidth: 1))
                                .clipShape(Capsule())
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(PressFeedbackStyle())
                    }

                    Button {
                        Task { await parse() }
                    } label: {
                        HStack {
                            if isParsing {
                                ProgressView()
                                    .tint(.white)
                                Text("正在解析…")
                            } else {
                                Image(systemName: "wand.and.stars")
                                Text("解析去水印")
                            }
                        }
                        .font(.headline)
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity, minHeight: 56)
                        .background(input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                                    ? AnyShapeStyle(Color.gray.opacity(0.6))
                                    : AnyShapeStyle(LinearGradient(colors: [Color.cyan.opacity(0.9), Color.accentColor, Color.purple.opacity(0.9)], startPoint: .topLeading, endPoint: .bottomTrailing)))
                        .overlay(Capsule().stroke(Color.white.opacity(0.45), lineWidth: 1))
                        .clipShape(Capsule())
                        .shadow(color: Color.accentColor.opacity(0.55), radius: 18, y: 8)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(PressFeedbackStyle())
                    .disabled(isParsing || input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

                    if let errorMessage {
                        VStack(alignment: .leading, spacing: 10) {
                            Label(errorMessage, systemImage: "exclamationmark.triangle")
                                .foregroundStyle(.red)
                                .font(.subheadline)
                            Button {
                                Task { await parse() }
                            } label: {
                                Text("重试")
                                    .font(.headline)
                                    .frame(maxWidth: .infinity, minHeight: 48)
                                    .background(Color.red.opacity(0.12))
                                    .clipShape(RoundedRectangle(cornerRadius: 12))
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(PressFeedbackStyle())
                        }
                        .padding(12)
                        .background(Color.red.opacity(0.06))
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                    }

                    if let statusMessage {
                        Label(statusMessage, systemImage: "checkmark.circle")
                            .foregroundStyle(.green)
                            .font(.subheadline)
                    }

                    if let result {
                        resultSection(result)
                    }

                    Text("仅供个人收藏学习，图片和视频版权归原作者。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .center)
                        .padding(.top, 8)
                }
                .padding(16)
            }
            .background(
                LinearGradient(colors: [Color.accentColor.opacity(0.10), Color.clear, Color.purple.opacity(0.08)],
                               startPoint: .topLeading, endPoint: .bottomTrailing)
                    .ignoresSafeArea()
            )
            .navigationTitle(appTitle)
            .onAppear { checkClipboard() }
            .onReceive(NotificationCenter.default.publisher(for: UIApplication.didBecomeActiveNotification)) { _ in
                checkClipboard()
            }
        }
    }

    @ViewBuilder
    private func resultSection(_ work: ParsedWork) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("解析结果")
                .font(.title3.weight(.semibold))
            if !work.author.isEmpty {
                Text(work.author)
                    .font(.headline)
            }
            if !work.title.isEmpty {
                Text(work.title)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }

            if work.isVideo, let videoURL = work.videoURL {
                if let cover = work.coverURL, let url = URL(string: cover) {
                    AsyncImage(url: url) { image in
                        image.resizable().scaledToFit()
                    } placeholder: {
                        Color.secondary.opacity(0.1)
                    }
                    .frame(maxWidth: .infinity)
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                }
                Button {
                    Task { await saveVideo(videoURL) }
                } label: {
                    HStack {
                        if isSavingVideo {
                            ProgressView().tint(.white)
                            Text("正在保存视频…")
                        } else {
                            Image(systemName: "arrow.down.to.line")
                            Text("保存无水印视频到相册")
                        }
                    }
                    .font(.headline)
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity, minHeight: 54)
                    .background(LinearGradient(colors: [Color.mint.opacity(0.9), Color.green, Color.teal.opacity(0.9)], startPoint: .topLeading, endPoint: .bottomTrailing))
                    .overlay(Capsule().stroke(Color.white.opacity(0.45), lineWidth: 1))
                    .clipShape(Capsule())
                    .shadow(color: Color.green.opacity(0.5), radius: 18, y: 8)
                    .contentShape(Rectangle())
                }
                .buttonStyle(PressFeedbackStyle())
                .disabled(isSavingVideo)

                copyLinkButton(videoURL, label: "复制视频直链")
            } else {
                Text("共 \(work.imageURLs.count) 张原图")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)

                Button {
                    Task { await saveAll(work) }
                } label: {
                    HStack {
                        if isSavingAll {
                            ProgressView().tint(.white)
                            Text(statusMessage ?? "正在保存…")
                        } else {
                            Image(systemName: "arrow.down.to.line")
                            Text("一次性下载全部图片（\(work.imageURLs.count) 张）")
                        }
                    }
                    .font(.headline)
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity, minHeight: 54)
                    .background(LinearGradient(colors: [Color.mint.opacity(0.9), Color.green, Color.teal.opacity(0.9)], startPoint: .topLeading, endPoint: .bottomTrailing))
                    .overlay(Capsule().stroke(Color.white.opacity(0.45), lineWidth: 1))
                    .clipShape(Capsule())
                    .shadow(color: Color.green.opacity(0.5), radius: 18, y: 8)
                    .contentShape(Rectangle())
                }
                .buttonStyle(PressFeedbackStyle())
                .disabled(isSavingAll)

                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 12) {
                    ForEach(Array(work.imageURLs.enumerated()), id: \.offset) { index, urlString in
                        VStack(spacing: 8) {
                            if let url = URL(string: urlString) {
                                AsyncImage(url: url) { image in
                                    image.resizable().scaledToFill()
                                } placeholder: {
                                    Color.secondary.opacity(0.1)
                                }
                                .frame(height: 220)
                                .frame(maxWidth: .infinity)
                                .clipped()
                                .clipShape(RoundedRectangle(cornerRadius: 10))
                            }
                            Button {
                                Task { await saveOne(urlString, index: index) }
                            } label: {
                                HStack {
                                    if savingIndex == index {
                                        ProgressView()
                                        Text("保存中…")
                                    } else {
                                        Image(systemName: "square.and.arrow.down")
                                        Text("保存第 \(index + 1) 张")
                                    }
                                }
                                .font(.subheadline.weight(.semibold))
                                .frame(maxWidth: .infinity, minHeight: 46)
                                .background(Color.accentColor.opacity(0.12))
                                .clipShape(RoundedRectangle(cornerRadius: 10))
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(PressFeedbackStyle())
                            .disabled(savingIndex != nil || isSavingAll)
                        }
                    }
                }
            }
        }
        .padding(12)
        .background(.ultraThinMaterial)
        .overlay(RoundedRectangle(cornerRadius: 20).stroke(Color.white.opacity(0.3), lineWidth: 1))
        .clipShape(RoundedRectangle(cornerRadius: 20))
    }

    private func copyLinkButton(_ link: String, label: String) -> some View {
        Button {
            UIPasteboard.general.string = link
            statusMessage = "直链已复制"
        } label: {
            Label(label, systemImage: "doc.on.doc")
                .frame(maxWidth: .infinity, minHeight: 48)
                .background(Color.secondary.opacity(0.15))
                .clipShape(RoundedRectangle(cornerRadius: 12))
                .contentShape(Rectangle())
        }
        .buttonStyle(PressFeedbackStyle())
    }

    private func checkClipboard() {
        // 只判断剪贴板有没有文本，不直接读取内容，避免系统频繁弹粘贴提示
        clipboardHasLink = UIPasteboard.general.hasStrings && input.isEmpty
    }

    private func parse() async {
        inputFocused = false
        isParsing = true
        errorMessage = nil
        statusMessage = nil
        defer { isParsing = false }
        do {
            let work = try await DouyinParser.parse(input: input)
            result = work
            HistoryStore.shared.add(work)
            statusMessage = work.isVideo ? "解析成功，拿到无水印视频" : "解析成功，拿到 \(work.imageURLs.count) 张原图"
        } catch {
            result = nil
            errorMessage = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        }
    }

    private func saveOne(_ urlString: String, index: Int) async {
        savingIndex = index
        errorMessage = nil
        defer { savingIndex = nil }
        do {
            try await Downloader.saveImage(urlString: urlString)
            statusMessage = "第 \(index + 1) 张已保存到相册"
        } catch {
            errorMessage = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        }
    }

    private func saveAll(_ work: ParsedWork) async {
        isSavingAll = true
        errorMessage = nil
        defer { isSavingAll = false }
        let outcome = await Downloader.saveImages(urlStrings: work.imageURLs) { done, total in
            Task { @MainActor in
                statusMessage = "正在保存 \(done)/\(total)…"
            }
        }
        if outcome.failed == 0 {
            statusMessage = "\(outcome.saved) 张原图已全部保存到相册"
        } else {
            statusMessage = "保存成功 \(outcome.saved) 张，失败 \(outcome.failed) 张，可逐张重试"
        }
    }

    private func saveVideo(_ urlString: String) async {
        isSavingVideo = true
        errorMessage = nil
        defer { isSavingVideo = false }
        do {
            try await Downloader.saveVideo(urlString: urlString)
            statusMessage = "无水印视频已保存到相册"
        } catch {
            errorMessage = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        }
    }
}

// MARK: - 历史页

final class HistoryStore: ObservableObject {
    static let shared = HistoryStore()
    @Published private(set) var items: [HistoryItem] = []
    private let key = "parseHistory"

    private init() { load() }

    func add(_ work: ParsedWork) {
        items.removeAll { $0.work.workID == work.workID }
        items.insert(HistoryItem(work: work), at: 0)
        if items.count > 50 { items = Array(items.prefix(50)) }
        save()
    }

    func remove(at offsets: IndexSet) {
        items.remove(atOffsets: offsets)
        save()
    }

    func clear() {
        items = []
        save()
    }

    private func load() {
        guard let data = UserDefaults.standard.data(forKey: key),
              let decoded = try? JSONDecoder().decode([HistoryItem].self, from: data) else { return }
        items = decoded
    }

    private func save() {
        if let data = try? JSONEncoder().encode(items) {
            UserDefaults.standard.set(data, forKey: key)
        }
    }
}

struct HistoryView: View {
    @ObservedObject private var store = HistoryStore.shared
    @State private var statusMessage: String?
    @State private var savingID: String?

    var body: some View {
        NavigationStack {
            Group {
                if store.items.isEmpty {
                    VStack(spacing: 12) {
                        Image(systemName: "clock.arrow.circlepath")
                            .font(.largeTitle)
                            .foregroundStyle(.secondary)
                        Text("还没有解析记录")
                            .foregroundStyle(.secondary)
                    }
                } else {
                    List {
                        if let statusMessage {
                            Text(statusMessage)
                                .font(.subheadline)
                                .foregroundStyle(.green)
                        }
                        ForEach(store.items) { item in
                            HStack(spacing: 12) {
                                if let cover = item.work.coverURL, let url = URL(string: cover) {
                                    AsyncImage(url: url) { image in
                                        image.resizable().scaledToFill()
                                    } placeholder: {
                                        Color.secondary.opacity(0.1)
                                    }
                                    .frame(width: 56, height: 72)
                                    .clipped()
                                    .clipShape(RoundedRectangle(cornerRadius: 8))
                                }
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(item.work.title.isEmpty ? "分享作品" : item.work.title)
                                        .font(.body.weight(.semibold))
                                        .lineLimit(2)
                                    Text(item.work.isVideo
                                         ? "视频 · \(item.work.author)"
                                         : "\(item.work.imageURLs.count) 张图 · \(item.work.author)")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                    Text(item.work.parsedAt, style: .date)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                Button {
                                    Task { await saveAgain(item) }
                                } label: {
                                    if savingID == item.id {
                                        ProgressView()
                                    } else {
                                        Image(systemName: "square.and.arrow.down")
                                            .font(.title3)
                                    }
                                }
                                .frame(width: 48, height: 48)
                                .contentShape(Rectangle())
                                .buttonStyle(PressFeedbackStyle())
                                .disabled(savingID != nil)
                            }
                            .padding(.vertical, 4)
                        }
                        .onDelete { store.remove(at: $0) }
                    }
                }
            }
            .navigationTitle("解析历史")
            .toolbar {
                if !store.items.isEmpty {
                    Button("清空") { store.clear() }
                }
            }
        }
    }

    private func saveAgain(_ item: HistoryItem) async {
        savingID = item.id
        defer { savingID = nil }
        if item.work.isVideo, let videoURL = item.work.videoURL {
            do {
                try await Downloader.saveVideo(urlString: videoURL)
                statusMessage = "视频已保存到相册"
            } catch {
                statusMessage = "保存失败，直链可能已过期，重新解析一次"
            }
        } else {
            let outcome = await Downloader.saveImages(urlStrings: item.work.imageURLs) { _, _ in }
            statusMessage = outcome.failed == 0
                ? "\(outcome.saved) 张已保存到相册"
                : "保存成功 \(outcome.saved) 张，失败 \(outcome.failed) 张，直链可能已过期，重新解析一次"
        }
    }
}

// MARK: - 设置页（个人信息可编辑，默认留空）

struct SettingsView: View {
    @AppStorage("customAppName") private var customAppName = ""
    @AppStorage("customContact") private var customContact = ""
    @AppStorage("customAbout") private var customAbout = ""

    private var versionText: String {
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0"
        let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "1"
        return "\(version) (\(build))"
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("显示信息（自己改）") {
                    TextField("App 名称（留空显示「去水印」）", text: $customAppName)
                    TextField("联系方式（留空不显示）", text: $customContact)
                    TextField("关于文案（留空不显示）", text: $customAbout, axis: .vertical)
                        .lineLimit(3...6)
                    Text("这里改的是 App 里显示的名称和文案；桌面图标下面的名字是打包时定的，改名需要重新打包。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                if !customContact.isEmpty || !customAbout.isEmpty {
                    Section("关于") {
                        if !customAbout.isEmpty { Text(customAbout) }
                        if !customContact.isEmpty { Text("联系方式：\(customContact)") }
                    }
                }
                Section("说明") {
                    Text("仅供个人收藏学习，版权归原作者。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    HStack {
                        Text("版本")
                        Spacer()
                        Text(versionText).foregroundStyle(.secondary)
                    }
                }
            }
            .navigationTitle("设置")
        }
    }
}

// MARK: - 按钮按压反馈（整块可点）

struct PressFeedbackStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(configuration.isPressed ? 0.8 : 1)
            .scaleEffect(configuration.isPressed ? 0.96 : 1)
            .brightness(configuration.isPressed ? 0.06 : 0)
            .animation(.spring(response: 0.32, dampingFraction: 0.55), value: configuration.isPressed)
    }
}
