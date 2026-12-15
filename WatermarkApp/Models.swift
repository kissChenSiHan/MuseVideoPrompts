import Foundation

struct ParsedWork: Identifiable, Codable, Equatable {
    var id: String { workID }
    let workID: String
    let title: String
    let author: String
    let isVideo: Bool
    let imageURLs: [String]
    let videoURL: String?
    let coverURL: String?
    let sourceLink: String
    let parsedAt: Date
}

struct HistoryItem: Identifiable, Codable, Equatable {
    var id: String { work.workID + "-\(work.parsedAt.timeIntervalSince1970)" }
    let work: ParsedWork
}

enum ParseError: LocalizedError {
    case noLinkFound
    case unsupportedLink
    case network(String)
    case workNotFound
    case noMedia
    case blocked

    var errorDescription: String? {
        switch self {
        case .noLinkFound:
            return "没找到链接，把抖音分享的整段文案粘贴进来就行"
        case .unsupportedLink:
            return "这个链接不是抖音作品链接，换一个试试"
        case .network(let message):
            return "网络请求失败：\(message)，检查网络后重试"
        case .workNotFound:
            return "作品不存在或已被删除，也可能设成了私密"
        case .noMedia:
            return "解析到了作品，但没拿到图片或视频地址，稍后重试"
        case .blocked:
            return "抖音暂时拦截了这次请求，过一会儿再试"
        }
    }
}
