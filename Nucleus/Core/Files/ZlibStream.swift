import Foundation
import zlib

enum ZlibStream {
    static func compress(_ data: Data) throws -> Data {
        var length = compressBound(uLong(data.count))
        var result = Data(count: Int(length))
        let status = result.withUnsafeMutableBytes { output in
            data.withUnsafeBytes { input in
                compress2(
                    output.bindMemory(to: Bytef.self).baseAddress, &length, input.bindMemory(to: Bytef.self).baseAddress, uLong(data.count),
                    Z_DEFAULT_COMPRESSION
                )
            }
        }
        guard status == Z_OK else { throw MetadataError.notCleaned }
        return result.prefix(Int(length))
    }

    static func decompress(_ data: Data, limit: Int) throws -> Data {
        guard data.count <= Int(UInt32.max) else { throw MetadataError.unsupportedDocument }
        var stream = z_stream()
        guard inflateInit_(&stream, ZLIB_VERSION, Int32(MemoryLayout<z_stream>.size)) == Z_OK else { throw MetadataError.unsupportedDocument }
        defer { inflateEnd(&stream) }
        var result = Data()
        var chunk = [UInt8](repeating: 0, count: 65_536)
        return try data.withUnsafeBytes { input in
            stream.next_in = UnsafeMutablePointer(mutating: input.bindMemory(to: Bytef.self).baseAddress)
            stream.avail_in = uInt(input.count)
            var status = Z_OK
            while status == Z_OK {
                let count = chunk.withUnsafeMutableBufferPointer { output in
                    stream.next_out = output.baseAddress
                    stream.avail_out = uInt(output.count)
                    status = inflate(&stream, Z_NO_FLUSH)
                    return output.count - Int(stream.avail_out)
                }
                result.append(contentsOf: chunk[..<count])
                guard result.count <= limit else { throw MetadataError.unsupportedDocument }
            }
            guard status == Z_STREAM_END else { throw MetadataError.unsupportedDocument }
            return result
        }
    }
}
