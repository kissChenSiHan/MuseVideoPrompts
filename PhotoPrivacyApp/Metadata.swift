import Foundation
import ImageIO
import UniformTypeIdentifiers
import UIKit

struct MetaItem: Identifiable {
    let id = UUID()
    let name: String
    let value: String
}

struct MetaGroup: Identifiable {
    let id = UUID()
    let title: String
    let icon: String
    let items: [MetaItem]
}

struct PhotoInfo {
    let groups: [MetaGroup]
    let hasGPS: Bool
    let gpsText: String?
    let deviceText: String?
    let timeText: String?
    let hasEXIF: Bool
    let descriptionText: String?
    let pixelWidth: Int
    let pixelHeight: Int
    let formatName: String
}

enum CleanMode: String, CaseIterable, Identifiable {
    case locationOnly = "只清位置"
    case all = "清理全部隐私参数"
    var id: String { rawValue }
    var detail: String {
        switch self {
        case .locationOnly: return "去掉 GPS 定位，保留设备和拍摄参数"
        case .all: return "去掉位置、设备、时间等全部元数据"
        }
    }
}

enum MetadataEngine {

    static func parse(data: Data) -> PhotoInfo? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        let type = CGImageSourceGetType(source) as String?
        let props = (CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [String: Any]) ?? [:]
        let tiff = props[kCGImagePropertyTIFFDictionary as String] as? [String: Any] ?? [:]
        let exif = props[kCGImagePropertyExifDictionary as String] as? [String: Any] ?? [:]
        let gps = props[kCGImagePropertyGPSDictionary as String] as? [String: Any] ?? [:]

        func s(_ dict: [String: Any], _ key: CFString) -> String? {
            guard let v = dict[key as String] else { return nil }
            if let str = v as? String {
                let t = str.trimmingCharacters(in: .whitespacesAndNewlines)
                return t.isEmpty ? nil : t
            }
            if let n = v as? NSNumber { return formatNumber(n.doubleValue) }
            if let arr = v as? [Any], let first = arr.first {
                if let n = first as? NSNumber { return formatNumber(n.doubleValue) }
                if let str = first as? String { return str }
            }
            return "\(v)"
        }
        func d(_ dict: [String: Any], _ key: CFString) -> Double? {
            if let n = dict[key as String] as? NSNumber { return n.doubleValue }
            if let arr = dict[key as String] as? [Any], let n = arr.first as? NSNumber { return n.doubleValue }
            return nil
        }

        let make = s(tiff, kCGImagePropertyTIFFMake)
        let model = s(tiff, kCGImagePropertyTIFFModel)
        let software = s(tiff, kCGImagePropertyTIFFSoftware)
        let deviceText = [make, model].compactMap { $0 }.joined(separator: " ")

        let width = (props[kCGImagePropertyPixelWidth as String] as? NSNumber)?.intValue ?? 0
        let height = (props[kCGImagePropertyPixelHeight as String] as? NSNumber)?.intValue ?? 0
        let colorModel = s(props, kCGImagePropertyColorModel)
        let profile = s(props, kCGImagePropertyProfileName)
        let depth = s(props, kCGImagePropertyDepth)

        let formatName: String = {
            if let type, let ut = UTType(type) {
                return ut.preferredFilenameExtension?.uppercased() ?? type
            }
            return "未知"
        }()

        // GPS
        var gpsText: String? = nil
        if let lat = d(gps, kCGImagePropertyGPSLatitude),
           let lon = d(gps, kCGImagePropertyGPSLongitude) {
            let latRef = s(gps, kCGImagePropertyGPSLatitudeRef) ?? "N"
            let lonRef = s(gps, kCGImagePropertyGPSLongitudeRef) ?? "E"
            let latVal = latRef == "S" ? -lat : lat
            let lonVal = lonRef == "W" ? -lon : lon
            gpsText = String(format: "%.6f, %.6f", latVal, lonVal)
        }
        let altitude = d(gps, kCGImagePropertyGPSAltitude)

        // Shooting params
        let iso = s(exif, kCGImagePropertyExifISOSpeedRatings)
        let fNumber = d(exif, kCGImagePropertyExifFNumber)
        let exposure = d(exif, kCGImagePropertyExifExposureTime)
        let focal = d(exif, kCGImagePropertyExifFocalLength)
        let focal35 = s(exif, kCGImagePropertyExifFocalLenIn35mmFilm)
        let flashVal = (exif[kCGImagePropertyExifFlash as String] as? NSNumber)?.intValue
        let wbVal = (exif[kCGImagePropertyExifWhiteBalance as String] as? NSNumber)?.intValue
        let lensMake = s(exif, kCGImagePropertyExifLensMake)
        let lensModel = s(exif, kCGImagePropertyExifLensModel)

        let timeOriginal = s(exif, kCGImagePropertyExifDateTimeOriginal)
        let timeTIFF = s(tiff, kCGImagePropertyTIFFDateTime)
        let timeText = timeOriginal ?? timeTIFF

        func item(_ name: String, _ value: String?) -> MetaItem {
            MetaItem(name: name, value: value ?? "无")
        }

        let groups: [MetaGroup] = [
            MetaGroup(title: "设备", icon: "iphone", items: [
                item("品牌", make),
                item("型号", model),
                item("软件", software)
            ]),
            MetaGroup(title: "镜头", icon: "camera.aperture", items: [
                item("镜头品牌", lensMake),
                item("镜头型号", lensModel)
            ]),
            MetaGroup(title: "拍摄参数", icon: "slider.horizontal.3", items: [
                item("ISO", iso),
                item("光圈", fNumber.map { "f/" + formatNumber($0) }),
                item("快门", exposure.map { formatExposure($0) }),
                item("焦距", focal.map { formatNumber($0) + " mm" }),
                item("等效焦距", focal35.map { $0 + " mm" }),
                item("闪光灯", flashVal.map { ($0 & 1) == 1 ? "已闪光" : "未闪光" }),
                item("白平衡", wbVal.map { $0 == 0 ? "自动" : "手动" })
            ]),
            MetaGroup(title: "时间", icon: "clock", items: [
                item("拍摄时间", timeText)
            ]),
            MetaGroup(title: "位置", icon: "location", items: [
                item("GPS 坐标", gpsText),
                item("海拔", altitude.map { formatNumber($0) + " m" })
            ]),
            MetaGroup(title: "说明·版权", icon: "text.quote", items: [
                item("说明", s(tiff, kCGImagePropertyTIFFImageDescription)),
                item("作者", s(tiff, kCGImagePropertyTIFFArtist)),
                item("版权", s(tiff, kCGImagePropertyTIFFCopyright))
            ]),
            MetaGroup(title: "文件", icon: "doc", items: [
                item("尺寸", (width > 0 && height > 0) ? "\(width) × \(height)" : nil),
                item("格式", formatName),
                item("文件大小", ByteCountFormatter.string(fromByteCount: Int64(data.count), countStyle: .file)),
                item("色彩空间", profile ?? colorModel),
                item("位深度", depth.map { $0 + " bit" })
            ])
        ]

        return PhotoInfo(
            groups: groups,
            hasGPS: gpsText != nil,
            gpsText: gpsText,
            deviceText: deviceText.isEmpty ? nil : deviceText,
            timeText: timeText,
            hasEXIF: !exif.isEmpty || !tiff.isEmpty,
            descriptionText: s(tiff, kCGImagePropertyTIFFImageDescription) ?? s(tiff, kCGImagePropertyTIFFCopyright) ?? s(tiff, kCGImagePropertyTIFFArtist),
            pixelWidth: width,
            pixelHeight: height,
            formatName: formatName
        )
    }

    /// Generate a cleaned copy. Returns (data, fileExtension).
    static func clean(data: Data, mode: CleanMode) -> (Data, String)? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        let sourceType = CGImageSourceGetType(source) as String?
        let isPNG = sourceType == UTType.png.identifier
        let isHEIC = sourceType == UTType.heic.identifier || sourceType == UTType.heif.identifier

        switch mode {
        case .locationOnly:
            // Keep pixels + other metadata, drop GPS dictionary only.
            let outType: UTType = isPNG ? .png : (isHEIC ? .heic : .jpeg)
            let output = NSMutableData()
            guard let dest = CGImageDestinationCreateWithData(output, outType.identifier as CFString, 1, nil) else { return nil }
            var props = (CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [String: Any]) ?? [:]
            props.removeValue(forKey: kCGImagePropertyGPSDictionary as String)
            // Also drop IPTC location fields if present
            if var iptc = props[kCGImagePropertyIPTCDictionary as String] as? [String: Any] {
                for key in Array(iptc.keys) where key.lowercased().contains("location") || key.lowercased().contains("city") || key.lowercased().contains("country") || key.lowercased().contains("province") || key.lowercased().contains("sublocation") {
                    iptc.removeValue(forKey: key)
                }
                props[kCGImagePropertyIPTCDictionary as String] = iptc
            }
            if outType == .jpeg {
                props[kCGImageDestinationLossyCompressionQuality as String] = 0.95
            }
            CGImageDestinationAddImageFromSource(dest, source, 0, props as CFDictionary)
            guard CGImageDestinationFinalize(dest) else { return nil }
            return (output as Data, outType.preferredFilenameExtension ?? "jpg")

        case .all:
            // Re-encode pixels only, orientation baked in, no metadata written.
            guard let image = UIImage(data: data) else { return nil }
            let renderer = UIGraphicsImageRenderer(size: image.size)
            let normalized = renderer.image { _ in
                image.draw(in: CGRect(origin: .zero, size: image.size))
            }
            if isPNG {
                guard let png = normalized.pngData() else { return nil }
                return (png, "png")
            } else {
                guard let jpg = normalized.jpegData(compressionQuality: 0.95) else { return nil }
                return (jpg, "jpg")
            }
        }
    }

    private static func formatNumber(_ v: Double) -> String {
        if v == v.rounded() && abs(v) < 1_000_000 {
            return String(Int(v))
        }
        var str = String(format: "%.2f", v)
        while str.hasSuffix("0") { str.removeLast() }
        if str.hasSuffix(".") { str.removeLast() }
        return str
    }

    private static func formatExposure(_ v: Double) -> String {
        if v >= 1 { return formatNumber(v) + " 秒" }
        if v > 0 { return "1/\(Int((1.0 / v).rounded())) 秒" }
        return formatNumber(v)
    }
}
