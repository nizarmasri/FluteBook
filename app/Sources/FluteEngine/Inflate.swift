import Compression
import Foundation

/// Decompress zlib-wrapped data (Python `zlib.compress`): strip the 2-byte header, raw-inflate the rest.
public func zlibInflate(_ data: Data) -> Data? {
    guard data.count > 6 else { return nil }
    let body = data.subdata(in: 2..<(data.count - 4))
    var capacity = max(64 * 1024, body.count * 12)
    for _ in 0..<5 {
        var out = Data(count: capacity)
        let n = out.withUnsafeMutableBytes { dst in
            body.withUnsafeBytes { src in
                compression_decode_buffer(dst.bindMemory(to: UInt8.self).baseAddress!, capacity,
                                          src.bindMemory(to: UInt8.self).baseAddress!, body.count, nil, COMPRESSION_ZLIB)
            }
        }
        if n > 0 && n < capacity { out.count = n; return out }
        capacity *= 4
    }
    return nil
}
