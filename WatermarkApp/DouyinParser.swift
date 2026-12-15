import Foundation

/// 原创解析实现：粘贴分享链接 -> 跟随跳转拿到作品ID -> 读取抖音公开分享页
/// 内嵌数据（window._ROUTER_DATA）-> 提取原始媒体地址。原图/原视频本身无水印，
/// 水印是抖音 App 保存时加上去的，所以直接保存原始地址即为去水印版本。
/// 不登录抖音账号，不调用任何第三方解析站接口。
enum DouyinParser {

    private static let mobileUA =
        "Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Mobile/15E148 Safari/604.1"
    private static let desktopUA =
        "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0 Safari/537.36"

    // MARK: - 链接提取

    /// 从整段分享文案里提取第一个链接
    static func extractLink(from text: String) -> String? {
        let pattern = #"https?://[^\s，。；、）】」』"']+"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return nil }
        let range = NSRange(text.startIndex..., in: text)
        guard let match = regex.firstMatch(in: text, range: range),
              let r = Range(match.range, in: text) else { return nil }
        var link = String(text[r])
        while let last = link.last, ".,;:!?".contains(last) { link.removeLast() }
        return link
    }

    /// 从链接里提取作品ID和类型（note图文 / video视频）
    static func workIDAndType(from urlString: String) -> (id: String, isVideo: Bool)? {
        let pattern = #"(note|video)/(\d{10,})"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return nil }
        let range = NSRange(urlString.startIndex..., in: urlString)
        guard let match = regex.firstMatch(in: urlString, range: range),
              let typeRange = Range(match.range(at: 1), in: urlString),
              let idRange = Range(match.range(at: 2), in: urlString) else { return nil }
        return (String(urlString[idRange]), urlString[typeRange] == "video")
    }

    // MARK: - 主入口

    static func parse(input: String) async throws -> ParsedWork {
        guard let link = extractLink(from: input) else { throw ParseError.noLinkFound }
        guard link.contains("douyin.com") else { throw ParseError.unsupportedLink }

        // 1. 跟随短链接跳转，拿到作品ID
        var resolved = link
        if workIDAndType(from: link) == nil {
            resolved = try await resolveRedirect(link)
        }
        guard let (workID, isVideoHint) = workIDAndType(from: resolved) else {
            throw ParseError.unsupportedLink
        }

        // 2. 多条备用路线依次尝试
        var lastError: Error = ParseError.workNotFound
        let shareTypes = isVideoHint ? ["video", "note"] : ["note", "video"]
        for type in shareTypes {
            do {
                let item = try await fetchSharePageItem(type: type, workID: workID)
                return try makeWork(item: item, workID: workID, sourceLink: link)
            } catch {
                lastError = error
            }
        }
        do {
            let item = try await fetchDetailAPIItem(workID: workID)
            return try makeWork(item: item, workID: workID, sourceLink: link)
        } catch {
            lastError = error
        }
        throw lastError
    }

    // MARK: - 路线一：公开分享页内嵌数据

    private static func fetchSharePageItem(type: String, workID: String) async throws -> [String: Any] {
        let urlString = "https://www.iesdouyin.com/share/\(type)/\(workID)/"
        guard let url = URL(string: urlString) else { throw ParseError.unsupportedLink }
        var request = URLRequest(url: url)
        request.setValue(mobileUA, forHTTPHeaderField: "User-Agent")
        request.timeoutInterval = 20
        let (data, response) = try await dataTask(request)
        if let http = response as? HTTPURLResponse, http.statusCode == 403 || http.statusCode == 429 {
            throw ParseError.blocked
        }
        guard let html = String(data: data, encoding: .utf8) else { throw ParseError.workNotFound }
        guard let routerData = extractRouterData(from: html) else { throw ParseError.workNotFound }
        guard let item = findWorkItem(in: routerData, workID: workID) else { throw ParseError.workNotFound }
        return item
    }

    /// 提取 window._ROUTER_DATA = {...} 的 JSON
    static func extractRouterData(from html: String) -> Any? {
        guard let markerRange = html.range(of: "window._ROUTER_DATA") else { return nil }
        let rest = html[markerRange.upperBound...]
        guard let braceIndex = rest.firstIndex(of: "{") else { return nil }
        var depth = 0
        var inString = false
        var escaped = false
        var index = braceIndex
        while index < rest.endIndex {
            let ch = rest[index]
            if inString {
                if escaped { escaped = false }
                else if ch == "\\" { escaped = true }
                else if ch == "\"" { inString = false }
            } else {
                if ch == "\"" { inString = true }
                else if ch == "{" { depth += 1 }
                else if ch == "}" {
                    depth -= 1
                    if depth == 0 {
                        let jsonText = String(rest[braceIndex...index])
                        return try? JSONSerialization.jsonObject(with: Data(jsonText.utf8))
                    }
                }
            }
            index = rest.index(after: index)
        }
        return nil
    }

    /// 在嵌套结构里找 aweme_id 匹配且带媒体的作品对象
    static func findWorkItem(in object: Any, workID: String) -> [String: Any]? {
        var candidates: [[String: Any]] = []
        func walk(_ value: Any) {
            if let dict = value as? [String: Any] {
                if let id = dict["aweme_id"] as? String, id == workID,
                   dict["images"] != nil || dict["video"] != nil {
                    candidates.append(dict)
                }
                for v in dict.values { walk(v) }
            } else if let array = value as? [Any] {
                for v in array { walk(v) }
            }
        }
        walk(object)
        // 优先带完整 images/video 的那一个
        return candidates.max { score($0) < score($1) }
    }

    private static func score(_ item: [String: Any]) -> Int {
        var s = 0
        if let images = item["images"] as? [Any] { s += images.count * 10 }
        if item["video"] != nil { s += 5 }
        if item["desc"] != nil { s += 1 }
        if item["author"] != nil { s += 1 }
        return s
    }

    // MARK: - 路线二：作品详情接口（备用）

    private static func fetchDetailAPIItem(workID: String) async throws -> [String: Any] {
        let urlString = "https://www.douyin.com/aweme/v1/web/aweme/detail/?aweme_id=\(workID)&aid=6383&device_platform=webapp&channel=channel_pc_web"
        guard let url = URL(string: urlString) else { throw ParseError.unsupportedLink }
        var request = URLRequest(url: url)
        request.setValue(desktopUA, forHTTPHeaderField: "User-Agent")
        request.setValue("https://www.douyin.com/", forHTTPHeaderField: "Referer")
        request.timeoutInterval = 20
        let (data, response) = try await dataTask(request)
        if let http = response as? HTTPURLResponse, http.statusCode != 200 {
            throw ParseError.blocked
        }
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let detail = json["aweme_detail"] as? [String: Any] else {
            throw ParseError.workNotFound
        }
        return detail
    }

    // MARK: - 组装结果

    private static func makeWork(item: [String: Any], workID: String, sourceLink: String) throws -> ParsedWork {
        let title = (item["desc"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        var author = ""
        if let authorDict = item["author"] as? [String: Any] {
            author = authorDict["nickname"] as? String ?? ""
        }

        var imageURLs: [String] = []
        if let images = item["images"] as? [[String: Any]] {
            for image in images {
                if let list = image["url_list"] as? [String], let first = list.first {
                    imageURLs.append(first)
                }
            }
        }

        var videoURL: String?
        var coverURL: String?
        if let video = item["video"] as? [String: Any] {
            // 优先最高码率的无水印播放地址
            if let bitRates = video["bit_rate"] as? [[String: Any]], !bitRates.isEmpty {
                let sorted = bitRates.sorted {
                    (($0["bit_rate"] as? Int) ?? 0) > (($1["bit_rate"] as? Int) ?? 0)
                }
                for entry in sorted {
                    if let playAddr = entry["play_addr"] as? [String: Any],
                       let list = playAddr["url_list"] as? [String],
                       let first = list.first {
                        videoURL = first
                        break
                    }
                }
            }
            if videoURL == nil,
               let playAddr = video["play_addr"] as? [String: Any],
               let list = playAddr["url_list"] as? [String] {
                videoURL = list.first
            }
            // 带水印地址的特征是 playwm，换成 play 即无水印
            videoURL = videoURL?.replacingOccurrences(of: "playwm", with: "play")
            if let cover = video["origin_cover"] as? [String: Any] ?? video["cover"] as? [String: Any],
               let list = cover["url_list"] as? [String] {
                coverURL = list.first
            }
        }
        if coverURL == nil { coverURL = imageURLs.first }

        let isVideo = imageURLs.isEmpty && videoURL != nil
        guard !imageURLs.isEmpty || videoURL != nil else { throw ParseError.noMedia }

        return ParsedWork(
            workID: workID,
            title: title,
            author: author,
            isVideo: isVideo,
            imageURLs: imageURLs,
            videoURL: videoURL,
            coverURL: coverURL,
            sourceLink: sourceLink,
            parsedAt: Date()
        )
    }

    // MARK: - 网络小工具

    private static func resolveRedirect(_ link: String) async throws -> String {
        guard let url = URL(string: link) else { throw ParseError.unsupportedLink }
        var request = URLRequest(url: url)
        request.setValue(mobileUA, forHTTPHeaderField: "User-Agent")
        request.timeoutInterval = 20
        let (_, response) = try await dataTask(request)
        return response.url?.absoluteString ?? link
    }

    private static func dataTask(_ request: URLRequest) async throws -> (Data, URLResponse) {
        do {
            return try await URLSession.shared.data(for: request)
        } catch {
            throw ParseError.network(error.localizedDescription)
        }
    }
}
