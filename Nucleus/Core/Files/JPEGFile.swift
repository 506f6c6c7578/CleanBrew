import Foundation

struct JPEGFile {
    private enum Marker {
        static let prefix: UInt8 = 0xFF
        static let start: UInt8 = 0xD8
        static let end: UInt8 = 0xD9
        static let scan: UInt8 = 0xDA
        static let comment: UInt8 = 0xFE
        static let jfif: UInt8 = 0xE0
        static let exif: UInt8 = 0xE1
        static let profile: UInt8 = 0xE2
        static let adobe: UInt8 = 0xEE
        static let applications: ClosedRange<UInt8> = 0xE0 ... 0xEF
        static let withinScan: Set<UInt8> = Set(0xD0 ... 0xD7).union([0x00])
    }

    private static let exifHeader = Array("Exif\0\0".utf8)
    private static let profileHeader = Array("ICC_PROFILE\0".utf8)

    let contents: Data

    func mainImage(keepsExif: Bool = true) -> Data? {
        contents.withUnsafeBytes { bytes in
            guard bytes.count > 4, bytes[0] == Marker.prefix, bytes[1] == Marker.start else { return nil }
            var result = Data(bytes[..<2])
            var position = 2
            while let marker = Self.marker(in: bytes, at: &position) {
                if marker == Marker.end {
                    result.append(contentsOf: [Marker.prefix, Marker.end])
                    return result
                }
                guard position + 2 <= bytes.count else { return nil }
                let length = Int(bytes[position]) << 8 | Int(bytes[position + 1])
                let payload = position + 2
                var end = position + length
                guard length >= 2, end <= bytes.count else { return nil }
                if marker == Marker.scan { end = Self.scanEnd(in: bytes, from: end) }
                if marker != Marker.exif || keepsExif, Self.isNeeded(marker, UnsafeRawBufferPointer(rebasing: bytes[payload ..< position + length])) {
                    result.append(contentsOf: [Marker.prefix, marker])
                    result.append(contentsOf: bytes[position ..< end])
                }
                position = end
            }
            return nil
        }
    }

    private static func marker(in bytes: UnsafeRawBufferPointer, at position: inout Int) -> UInt8? {
        guard position < bytes.count, bytes[position] == Marker.prefix else { return nil }
        while position < bytes.count, bytes[position] == Marker.prefix { position += 1 }
        guard position < bytes.count else { return nil }
        defer { position += 1 }
        return bytes[position]
    }

    private static func scanEnd(in bytes: UnsafeRawBufferPointer, from start: Int) -> Int {
        var position = start
        while position + 1 < bytes.count {
            if bytes[position] == Marker.prefix, bytes[position + 1] != Marker.prefix, !Marker.withinScan.contains(bytes[position + 1]) {
                return position
            }
            position += 1
        }
        return bytes.count
    }

    private static func isNeeded(_ marker: UInt8, _ payload: UnsafeRawBufferPointer) -> Bool {
        switch marker {
        case Marker.jfif, Marker.adobe: true
        case Marker.exif: payload.starts(with: exifHeader)
        case Marker.profile: payload.starts(with: profileHeader)
        case Marker.comment, Marker.applications: false
        default: true
        }
    }
}
