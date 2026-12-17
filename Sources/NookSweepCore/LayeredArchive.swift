import Foundation

// Inspect a bounded central directory only. Never extract, launch or request credentials.
extension SweepPlan {
    func verifyArchive() throws {
        let invalid = CleanupError.refused("封裝不完整、無法辨識、含連結或有受保護檔案")
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        let size = Int(try handle.seekToEnd())
        func read(_ offset: Int, _ count: Int) throws -> [UInt8] {
            guard offset >= 0, count > 0, offset + count <= size else { throw invalid }
            try handle.seek(toOffset: UInt64(offset))
            guard let data = try handle.read(upToCount: count), data.count == count else { throw invalid }
            return Array(data)
        }
        func field(_ bytes: [UInt8], _ offset: Int, _ width: Int = 2) -> Int {
            bytes[offset..<(offset + width)].reversed().reduce(0) { ($0 << 8) + Int($1) }
        }
        guard try read(0, 4) == [80, 75, 3, 4] else { throw invalid }
        let tail = try read(size - 22, 22)
        guard field(tail, 0, 4) == 0x06054b50, field(tail, 4, 4) == 0, field(tail, 20) == 0,
              field(tail, 8) == field(tail, 10) else { throw invalid }
        let length = field(tail, 12, 4)
        let start = field(tail, 16, 4)
        guard length <= 32 << 20, start + length == size - 22 else { throw invalid }
        let directory = try read(start, length)
        var offset = 0
        var identified = false
        for _ in 0..<field(tail, 10) {
            try Task.checkCancellation()
            guard offset + 46 <= length, field(directory, offset, 4) == 0x02014b50,
                  field(directory, offset + 8) & 1 == 0,
                  field(directory, offset + 40) & 0xf000 != 0xa000 else { throw invalid }
            let end = offset + 46 + field(directory, offset + 28)
            guard end <= length, let name = String(bytes: directory[(offset + 46)..<end], encoding: .utf8),
                  !name.isEmpty, !name.hasPrefix("/"), !name.contains("\0"), !name.contains("\\"),
                  !name.split(separator: "/").contains("..") else { throw invalid }
            let leaf = String(name.split(separator: "/").last ?? "")
            if sweepProtected(URL(fileURLWithPath: "/" + leaf, isDirectory: false)),
               leaf != "embedded.mobileprovision" { throw invalid }
            switch url.pathExtension {
            case "jar", "war", "ear":
                guard !name.split(separator: "/").contains(where: { $0 == ".git" || $0 == ".codegraph" }),
                      name.hasSuffix("/") || ["class", "xml", "properties", "kotlin_module", "mf", "sf", "rsa"]
                        .contains((leaf as NSString).pathExtension.lowercased()) else { throw invalid }
                if url.pathExtension == "jar" { identified = identified || name.hasSuffix(".class") }
                if url.pathExtension == "war" { identified = identified || name == "WEB-INF/web.xml" }
                if url.pathExtension == "ear" { identified = identified || name == "META-INF/application.xml" }
            case "apk": identified = identified || name == "AndroidManifest.xml"
            case "aab": identified = identified || name == "base/manifest/AndroidManifest.xml"
            case "ipa": identified = identified || name.wholeMatch(of: /Payload\/[^\/]+\.app\/Info\.plist/) != nil
            case "zip": identified = identified || name == "LarkSuite.app/Contents/Info.plist"
            default: throw invalid
            }
            offset = end + field(directory, offset + 30) + field(directory, offset + 32)
        }
        guard offset == length, identified else { throw invalid }
    }
}
