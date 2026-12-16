import SwiftUI
import PhotosUI
import Photos
import UniformTypeIdentifiers

private let gradient = LinearGradient(
    colors: [Color(red: 0.98, green: 0.45, blue: 0.72),
             Color(red: 0.72, green: 0.42, blue: 0.98),
             Color(red: 0.45, green: 0.55, blue: 1.0)],
    startPoint: .topLeading, endPoint: .bottomTrailing)

private let pageGradient = LinearGradient(
    colors: [Color(red: 1.0, green: 0.96, blue: 0.98),
             Color(red: 0.96, green: 0.94, blue: 1.0)],
    startPoint: .top, endPoint: .bottom)

struct PressableStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.97 : 1.0)
            .opacity(configuration.isPressed ? 0.85 : 1.0)
            .animation(.spring(response: 0.25, dampingFraction: 0.7), value: configuration.isPressed)
    }
}

enum AppTab: String, CaseIterable {
    case library = "照片库"
    case home = "首页"
    case about = "关于"
    var icon: String {
        switch self {
        case .library: return "photo.on.rectangle"
        case .home: return "house.fill"
        case .about: return "info.circle"
        }
    }
}

struct ContentView: View {
    @State private var tab: AppTab = .home
    @State private var pickerItem: PhotosPickerItem?
    @State private var showPicker = false
    @State private var showImporter = false
    @State private var imageData: Data?
    @State private var info: PhotoInfo?
    @State private var cleanMode: CleanMode = .all
    @State private var cleanedData: Data?
    @State private var cleanedInfo: PhotoInfo?
    @State private var cleanedURL: URL?
    @State private var cleanedExt = "jpg"
    @State private var message: String?
    @State private var showShare = false
    @State private var focusGroup: String?

    var body: some View {
        ZStack(alignment: .bottom) {
            pageGradient.ignoresSafeArea()
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(spacing: 16) {
                        header
                        if tab == .about {
                            aboutCard
                        } else {
                            if let data = imageData, let ui = UIImage(data: data) {
                                previewCard(ui)
                            }
                            if let info, info.hasGPS {
                                gpsWarning
                            }
                            bigPickCard
                            gridCards
                            cleanCard
                            if let info {
                                ForEach(info.groups) { group in
                                    groupCard(group).id(group.title)
                                }
                            }
                            if let cleanedInfo, let info {
                                compareCard(before: info, after: cleanedInfo)
                            }
                        }
                        Spacer(minLength: 90)
                    }
                    .padding(.horizontal, 18)
                    .padding(.top, 12)
                }
                .onChange(of: focusGroup) { _, newValue in
                    if let newValue {
                        withAnimation { proxy.scrollTo(newValue, anchor: .top) }
                    }
                }
            }
            bottomNav
        }
        .photosPicker(isPresented: $showPicker, selection: $pickerItem, matching: .images)
        .fileImporter(isPresented: $showImporter, allowedContentTypes: [.image]) { result in
            switch result {
            case .success(let url):
                let scoped = url.startAccessingSecurityScopedResource()
                defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                if let data = try? Data(contentsOf: url) {
                    load(data)
                } else {
                    message = "读取文件失败"
                }
            case .failure:
                message = "导入失败"
            }
        }
        .onChange(of: pickerItem) { _, newItem in
            guard let newItem else { return }
            Task {
                if let data = try? await newItem.loadTransferable(type: Data.self) {
                    await MainActor.run { load(data) }
                } else {
                    await MainActor.run { message = "读取照片失败" }
                }
            }
        }
        .sheet(isPresented: $showShare) {
            if let cleanedURL {
                ShareSheet(items: [cleanedURL])
            }
        }
        .alert("提示", isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })) {
            Button("好", role: .cancel) { message = nil }
        } message: {
            Text(message ?? "")
        }
    }

    private func load(_ data: Data) {
        imageData = data
        info = MetadataEngine.parse(data: data)
        cleanedData = nil
        cleanedInfo = nil
        cleanedURL = nil
        tab = .home
        if info == nil { message = "这张图片读不出参数" }
    }

    // MARK: - Sections

    private var header: some View {
        HStack(spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 14).fill(gradient)
                Image(systemName: "shield.lefthalf.filled")
                    .font(.system(size: 22, weight: .semibold))
                    .foregroundStyle(.white)
            }
            .frame(width: 48, height: 48)
            VStack(alignment: .leading, spacing: 2) {
                Text("图片隐私").font(.title2.bold())
                Text("查看参数 · 清理隐私").font(.subheadline).foregroundStyle(.secondary)
            }
            Spacer()
        }
        .padding(.top, 4)
    }

    private func previewCard(_ ui: UIImage) -> some View {
        Image(uiImage: ui)
            .resizable()
            .scaledToFit()
            .frame(maxHeight: 320)
            .clipShape(RoundedRectangle(cornerRadius: 24))
            .shadow(color: .black.opacity(0.12), radius: 14, y: 6)
    }

    private var gpsWarning: some View {
        HStack(spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
            Text("这张图带有 GPS 定位，分享前建议先清理位置")
                .font(.subheadline.weight(.semibold))
            Spacer()
        }
        .padding(14)
        .background(Color.orange.opacity(0.14), in: RoundedRectangle(cornerRadius: 18))
    }

    private var bigPickCard: some View {
        VStack(spacing: 12) {
            Button {
                showPicker = true
            } label: {
                VStack(spacing: 10) {
                    Image(systemName: "photo.badge.plus")
                        .font(.system(size: 34, weight: .semibold))
                    Text("从照片库选择").font(.title3.bold())
                    Text("查看这张图的全部参数").font(.subheadline).opacity(0.9)
                }
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 26)
                .background(gradient, in: RoundedRectangle(cornerRadius: 26))
                .contentShape(RoundedRectangle(cornerRadius: 26))
            }
            .buttonStyle(PressableStyle())

            Button {
                showImporter = true
            } label: {
                Label("从文件导入", systemImage: "folder")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 14)
                    .background(.white.opacity(0.85), in: RoundedRectangle(cornerRadius: 18))
                    .contentShape(RoundedRectangle(cornerRadius: 18))
            }
            .buttonStyle(PressableStyle())
        }
    }

    private var gridCards: some View {
        let columns = [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)]
        return LazyVGrid(columns: columns, spacing: 12) {
            gridCard(title: "拍摄时间", icon: "clock.fill",
                     value: info?.timeText ?? (info == nil ? "选图后查看" : "无"),
                     group: "时间")
            gridCard(title: "设备信息", icon: "iphone",
                     value: info?.deviceText ?? (info == nil ? "选图后查看" : "无"),
                     group: "设备")
            gridCard(title: "位置", icon: "location.fill",
                     value: info == nil ? "选图后查看" : (info?.gpsText ?? "无定位"),
                     group: "位置")
            gridCard(title: "说明·版权", icon: "text.quote",
                     value: info?.descriptionText ?? (info == nil ? "选图后查看" : "无"),
                     group: "说明·版权")
        }
    }

    private func gridCard(title: String, icon: String, value: String, group: String) -> some View {
        Button {
            if info == nil {
                showPicker = true
            } else {
                focusGroup = nil
                DispatchQueue.main.async { focusGroup = group }
            }
        } label: {
            VStack(alignment: .leading, spacing: 8) {
                ZStack {
                    Circle().fill(gradient).frame(width: 38, height: 38)
                    Image(systemName: icon).foregroundStyle(.white).font(.system(size: 16, weight: .semibold))
                }
                Text(title).font(.headline).foregroundStyle(.primary)
                Text(value).font(.caption).foregroundStyle(.secondary)
                    .lineLimit(2).multilineTextAlignment(.leading)
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity, minHeight: 108, alignment: .topLeading)
            .padding(14)
            .background(.white.opacity(0.88), in: RoundedRectangle(cornerRadius: 22))
            .contentShape(RoundedRectangle(cornerRadius: 22))
        }
        .buttonStyle(PressableStyle())
    }

    private var cleanCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("元数据清理", systemImage: "wand.and.stars")
                .font(.headline)
            ForEach(CleanMode.allCases) { mode in
                Button {
                    cleanMode = mode
                } label: {
                    HStack(spacing: 10) {
                        Image(systemName: cleanMode == mode ? "checkmark.circle.fill" : "circle")
                            .foregroundStyle(cleanMode == mode ? Color.purple : Color.secondary)
                            .font(.title3)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(mode.rawValue).font(.body.weight(.semibold)).foregroundStyle(.primary)
                            Text(mode.detail).font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                    }
                    .padding(12)
                    .background(cleanMode == mode ? Color.purple.opacity(0.10) : Color.white.opacity(0.6),
                                in: RoundedRectangle(cornerRadius: 16))
                    .contentShape(RoundedRectangle(cornerRadius: 16))
                }
                .buttonStyle(PressableStyle())
            }

            Button {
                runClean()
            } label: {
                Text(cleanedData == nil ? "清理并生成新图" : "重新清理")
                    .font(.headline).foregroundStyle(.white)
                    .frame(maxWidth: .infinity).padding(.vertical, 15)
                    .background(gradient, in: RoundedRectangle(cornerRadius: 18))
                    .contentShape(RoundedRectangle(cornerRadius: 18))
            }
            .buttonStyle(PressableStyle())
            .disabled(imageData == nil)
            .opacity(imageData == nil ? 0.45 : 1)

            if cleanedData != nil {
                HStack(spacing: 12) {
                    Button {
                        saveToAlbum()
                    } label: {
                        Label("保存到相册", systemImage: "square.and.arrow.down")
                            .font(.headline).frame(maxWidth: .infinity).padding(.vertical, 13)
                            .background(.white.opacity(0.9), in: RoundedRectangle(cornerRadius: 16))
                            .contentShape(RoundedRectangle(cornerRadius: 16))
                    }
                    .buttonStyle(PressableStyle())

                    Button {
                        showShare = true
                    } label: {
                        Label("分享", systemImage: "square.and.arrow.up")
                            .font(.headline).frame(maxWidth: .infinity).padding(.vertical, 13)
                            .background(.white.opacity(0.9), in: RoundedRectangle(cornerRadius: 16))
                            .contentShape(RoundedRectangle(cornerRadius: 16))
                    }
                    .buttonStyle(PressableStyle())
                }
            }
        }
        .padding(16)
        .background(.white.opacity(0.88), in: RoundedRectangle(cornerRadius: 24))
    }

    private func groupCard(_ group: MetaGroup) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Label(group.title, systemImage: group.icon).font(.headline)
            ForEach(group.items) { item in
                HStack(alignment: .top) {
                    Text(item.name).foregroundStyle(.secondary).frame(width: 86, alignment: .leading)
                    Text(item.value).fontWeight(.medium)
                    Spacer()
                }
                .font(.subheadline)
                if item.id != group.items.last?.id { Divider() }
            }
        }
        .padding(16)
        .background(.white.opacity(0.88), in: RoundedRectangle(cornerRadius: 22))
    }

    private func compareCard(before: PhotoInfo, after: PhotoInfo) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("清理前后对比", systemImage: "arrow.left.arrow.right").font(.headline)
            compareRow("位置", before.gpsText ?? "无", after.gpsText ?? "无")
            compareRow("设备", before.deviceText ?? "无", after.deviceText ?? "无")
            compareRow("拍摄时间", before.timeText ?? "无", after.timeText ?? "无")
            compareRow("说明·版权", before.descriptionText ?? "无", after.descriptionText ?? "无")
            compareRow("尺寸", "\(before.pixelWidth)×\(before.pixelHeight)", "\(after.pixelWidth)×\(after.pixelHeight)")
        }
        .padding(16)
        .background(Color.green.opacity(0.10), in: RoundedRectangle(cornerRadius: 22))
    }

    private func compareRow(_ name: String, _ a: String, _ b: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Text(name).foregroundStyle(.secondary).frame(width: 76, alignment: .leading)
            Text(a).lineLimit(2)
            Image(systemName: "arrow.right").font(.caption).foregroundStyle(.secondary)
            Text(b).fontWeight(.semibold).lineLimit(2)
            Spacer()
        }
        .font(.subheadline)
    }

    private var aboutCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("关于图片隐私", systemImage: "shield.lefthalf.filled").font(.headline)
            Text("离线运行，不用登录，没有广告。照片只在你的手机里处理，不会上传。")
            Text("可以查看设备、镜头、拍摄参数、时间、位置和说明·版权，并清理位置或全部隐私参数后保存、分享。")
            Text("清理会生成一张新图，原图不会被改动。")
        }
        .font(.subheadline)
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.white.opacity(0.88), in: RoundedRectangle(cornerRadius: 24))
    }

    private var bottomNav: some View {
        HStack(spacing: 6) {
            ForEach(AppTab.allCases, id: \.self) { item in
                Button {
                    if item == .library {
                        tab = .home
                        showPicker = true
                    } else {
                        tab = item
                    }
                } label: {
                    VStack(spacing: 3) {
                        Image(systemName: item.icon).font(.system(size: 19, weight: .semibold))
                        Text(item.rawValue).font(.caption2.weight(.semibold))
                    }
                    .foregroundStyle(tab == item ? .white : Color.secondary)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 9)
                    .background {
                        if tab == item {
                            Capsule().fill(gradient)
                        }
                    }
                    .contentShape(Capsule())
                }
                .buttonStyle(PressableStyle())
            }
        }
        .padding(6)
        .background(.ultraThinMaterial, in: Capsule())
        .shadow(color: .black.opacity(0.14), radius: 16, y: 6)
        .padding(.horizontal, 26)
        .padding(.bottom, 10)
    }

    // MARK: - Actions

    private func runClean() {
        guard let imageData else { return }
        guard let (data, ext) = MetadataEngine.clean(data: imageData, mode: cleanMode) else {
            message = "清理失败，换一张图试试"
            return
        }
        cleanedData = data
        cleanedExt = ext
        cleanedInfo = MetadataEngine.parse(data: data)
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("图片隐私-清理后.\(ext)")
        try? data.write(to: url, options: .atomic)
        cleanedURL = url
        message = cleanMode == .locationOnly ? "已生成去掉位置的新图" : "已生成清理全部隐私参数的新图"
    }

    private func saveToAlbum() {
        guard let cleanedData else { return }
        PHPhotoLibrary.requestAuthorization(for: .addOnly) { status in
            guard status == .authorized || status == .limited else {
                DispatchQueue.main.async { message = "没有相册保存权限，去设置里打开" }
                return
            }
            PHPhotoLibrary.shared().performChanges {
                let request = PHAssetCreationRequest.forAsset()
                request.addResource(with: .photo, data: cleanedData, options: nil)
            } completionHandler: { success, _ in
                DispatchQueue.main.async {
                    message = success ? "已保存到相册" : "保存失败"
                }
            }
        }
    }
}

struct ShareSheet: UIViewControllerRepresentable {
    let items: [Any]
    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }
    func updateUIViewController(_ vc: UIActivityViewController, context: Context) {}
}
