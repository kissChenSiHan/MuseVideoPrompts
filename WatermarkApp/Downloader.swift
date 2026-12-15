import Foundation
import Photos
import UIKit

enum SaveError: LocalizedError {
    case photoAccessDenied
    case downloadFailed(String)
    case saveFailed(String)

    var errorDescription: String? {
        switch self {
        case .photoAccessDenied:
            return "没有相册权限，去系统设置里给这个 App 开启「添加照片」权限"
        case .downloadFailed(let message):
            return "下载失败：\(message)"
        case .saveFailed(let message):
            return "保存到相册失败：\(message)"
        }
    }
}

enum Downloader {

    private static let ua =
        "Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Mobile/15E148 Safari/604.1"

    static func requestPhotoAccess() async throws {
        let status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
        guard status == .authorized || status == .limited else {
            throw SaveError.photoAccessDenied
        }
    }

    /// 下载一张图片并存入相册。WebP 转成高质量 JPEG 再存，保证相册兼容；
    /// JPEG/PNG 原样保存，不二次压缩。
    static func saveImage(urlString: String) async throws {
        try await requestPhotoAccess()
        let data = try await downloadData(urlString: urlString)
        let finalData: Data
        if isWebP(data), let image = UIImage(data: data),
           let jpeg = image.jpegData(compressionQuality: 0.95) {
            finalData = jpeg
        } else {
            finalData = data
        }
        try await PHPhotoLibrary.shared().performChanges {
            let request = PHAssetCreationRequest.forAsset()
            request.addResource(with: .photo, data: finalData, options: nil)
        }
    }

    /// 批量保存图片，返回成功张数；单张失败不中断其余
    static func saveImages(urlStrings: [String],
                           progress: @escaping (Int, Int) -> Void) async -> (saved: Int, failed: Int) {
        var saved = 0
        var failed = 0
        for (index, urlString) in urlStrings.enumerated() {
            do {
                try await saveImage(urlString: urlString)
                saved += 1
            } catch {
                failed += 1
            }
            progress(index + 1, urlStrings.count)
        }
        return (saved, failed)
    }

    static func saveVideo(urlString: String) async throws {
        try await requestPhotoAccess()
        guard let url = URL(string: urlString) else {
            throw SaveError.downloadFailed("视频地址无效")
        }
        var request = URLRequest(url: url)
        request.setValue(ua, forHTTPHeaderField: "User-Agent")
        request.setValue("https://www.douyin.com/", forHTTPHeaderField: "Referer")
        request.timeoutInterval = 120
        let tempURL: URL
        do {
            let (downloaded, response) = try await URLSession.shared.download(for: request)
            if let http = response as? HTTPURLResponse, http.statusCode != 200 {
                throw SaveError.downloadFailed("服务器返回 \(http.statusCode)")
            }
            tempURL = FileManager.default.temporaryDirectory
                .appendingPathComponent("watermark-\(UUID().uuidString).mp4")
            try FileManager.default.moveItem(at: downloaded, to: tempURL)
        } catch let error as SaveError {
            throw error
        } catch {
            throw SaveError.downloadFailed(error.localizedDescription)
        }
        defer { try? FileManager.default.removeItem(at: tempURL) }
        do {
            try await PHPhotoLibrary.shared().performChanges {
                let request = PHAssetCreationRequest.forAsset()
                request.addResource(with: .video, fileURL: tempURL, options: nil)
            }
        } catch {
            throw SaveError.saveFailed(error.localizedDescription)
        }
    }

    private static func downloadData(urlString: String) async throws -> Data {
        guard let url = URL(string: urlString) else {
            throw SaveError.downloadFailed("图片地址无效")
        }
        var request = URLRequest(url: url)
        request.setValue(ua, forHTTPHeaderField: "User-Agent")
        request.timeoutInterval = 60
        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            if let http = response as? HTTPURLResponse, http.statusCode != 200 {
                throw SaveError.downloadFailed("服务器返回 \(http.statusCode)")
            }
            guard !data.isEmpty else { throw SaveError.downloadFailed("下载到空文件") }
            return data
        } catch let error as SaveError {
            throw error
        } catch {
            throw SaveError.downloadFailed(error.localizedDescription)
        }
    }

    private static func isWebP(_ data: Data) -> Bool {
        guard data.count > 12 else { return false }
        let riff = data[0..<4]
        let webp = data[8..<12]
        return String(bytes: riff, encoding: .ascii) == "RIFF"
            && String(bytes: webp, encoding: .ascii) == "WEBP"
    }
}
