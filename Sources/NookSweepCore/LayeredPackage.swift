import Foundation

// Only stable, complete numeric versions. npm caret freezes every component
// through the first nonzero one, including the special ^0.0.x case.
func sweepSatisfies(_ spec: String, _ installed: String) -> Bool {
    func version(_ string: String) -> [Int]? {
        let parts = string.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 3, parts.allSatisfy({
            $0.wholeMatch(of: /0|[1-9][0-9]*/) != nil && Int($0) != nil
        }) else { return nil }
        return parts.compactMap { Int($0) }
    }
    let ranged = spec.hasPrefix("^") || spec.hasPrefix("~")
    guard let target = version(String(spec.dropFirst(ranged ? 1 : 0))), let actual = version(installed),
          !actual.lexicographicallyPrecedes(target) else { return false }
    if !ranged { return actual == target }
    let fixed = spec.hasPrefix("~") ? 2 : (target.firstIndex(where: { $0 != 0 }) ?? 2) + 1
    return actual.prefix(fixed) == target.prefix(fixed)
}

extension SweepPlan {
    func validatePackage() throws {
        let invalid = CleanupError.refused("需要可驗證的 npm v2/v3 鎖檔及已安裝套件。僅接受完整數字版本、^ 與 ~ 範圍。")
        func json(_ file: URL) throws -> [String: Any] {
            guard let object = try JSONSerialization.jsonObject(with: sweepData(file, limit: 32 << 20)) as? [String: Any]
            else { throw invalid }
            return object
        }
        let manifest = try json(guards[0])
        let lock = try json(guards[1])
        guard let version = lock["lockfileVersion"] as? Int, [2, 3].contains(version),
              let packages = lock["packages"] as? [String: [String: Any]],
              let root = packages[""], manifest["workspaces"] == nil, root["workspaces"] == nil else { throw invalid }
        try rejectOtherLockfiles()
        for field in ["name", "version"] {
            if let value = root[field] {
                guard let string = value as? String, manifest[field] as? String == string else { throw invalid }
            }
        }
        var pending = [(url, "")]
        var installed = [String: [String: Any]]()
        while let (directory, prefix) = pending.popLast() {
            try Task.checkCancellation()
            for child in try sweepChildren(directory) {
                if child.lastPathComponent == ".package-lock.json", prefix.isEmpty {
                    let hidden = try json(child)
                    guard hidden["lockfileVersion"] as? Int == 3,
                          let entries = hidden["packages"] as? [String: [String: Any]],
                          entries.count == packages.count - 1 else { throw invalid }
                    for (key, value) in entries {
                        guard !key.isEmpty, let version = value["version"] as? String,
                              packages[key]?["version"] as? String == version else { throw invalid }
                    }
                    continue
                }
                if child.lastPathComponent == ".bin" {
                    for entry in try sweepChildren(child) {
                        guard applicationFileType(try applicationStat(entry)) == S_IFLNK else { throw invalid }
                    }
                    continue
                }
                let scoped = child.lastPathComponent.hasPrefix("@")
                let modules = scoped ? try sweepChildren(child) : [child]
                guard !modules.isEmpty else { throw invalid }
                for module in modules {
                    let name = (scoped ? child.lastPathComponent + "/" : "") + module.lastPathComponent
                    let key = prefix + "node_modules/" + name
                    guard name.wholeMatch(of: /(@[A-Za-z0-9_-][\w.-]*\/)?[A-Za-z0-9_-][\w.-]*/) != nil,
                          let entry = packages[key], entry["link"] == nil,
                          let version = entry["version"] as? String, sweepSatisfies(version, version) else { throw invalid }
                    if let resolved = entry["resolved"] {
                        guard let raw = resolved as? String, let source = URL(string: raw),
                              source.scheme == "https", source.host != nil else { throw invalid }
                    }
                    let metadata = try json(module.appendingPathComponent("package.json"))
                    guard metadata["name"] as? String == name, metadata["version"] as? String == version else { throw invalid }
                    installed[key] = metadata
                    let nested = module.appendingPathComponent("node_modules")
                    if try sweepStat(nested) != nil { pending.append((nested, key + "/")) }
                }
            }
        }
        guard !installed.isEmpty else { throw invalid }
        var seen = Set<String>()
        var queue = [""]
        while let key = queue.popLast() {
            try Task.checkCancellation()
            guard seen.insert(key).inserted else { continue }
            guard let entry = packages[key], let metadata = key.isEmpty ? manifest : installed[key] else { throw invalid }
            var fields = ["dependencies", "optionalDependencies", "peerDependencies"]
            if key.isEmpty { fields.append("devDependencies") }
            for field in fields {
                if metadata[field] == nil && entry[field] == nil { continue }
                guard let declared = metadata[field] as? [String: String], entry[field] as? [String: String] == declared
                else { throw invalid }
                for (name, spec) in declared {
                    var prefix = key
                    while true {
                        let target = (prefix.isEmpty ? "" : prefix + "/") + "node_modules/" + name
                        if let locked = packages[target] {
                            guard installed[target] != nil, let version = locked["version"] as? String,
                                  sweepSatisfies(spec, version) else { throw invalid }
                            queue.append(target)
                            break
                        }
                        guard !prefix.isEmpty else { throw invalid }
                        prefix = prefix.range(of: "/node_modules/", options: .backwards).map {
                            String(prefix[..<$0.lowerBound])
                        } ?? ""
                    }
                }
            }
        }
        guard seen.count == installed.count + 1, seen.count == packages.count else { throw invalid }
    }
}

private let packageSourceExtensions: Set<String> = [
    "js", "mjs", "cjs", "ts", "mts", "cts", "jsx", "tsx", "map", "css", "scss", "less",
    "vue", "svelte", "node", "wasm", "gyp", "gypi", "cc", "h", "cpp", "hpp", "m", "mm",
    "woff", "woff2", "ttf", "svg", "html", "sh", "py", "flow", "proto", "graphql", "dylib"
]

func packageFileRecognized(_ file: URL) -> Bool {
    let name = file.lastPathComponent.lowercased()
    let stem = file.deletingPathExtension().lastPathComponent.lowercased()
    if ["package.json", ".package-lock.json", "tsconfig.json", "jsconfig.json", "bower.json",
        ".eslintrc", ".npmignore", ".editorconfig", "makefile", "cmakelists.txt"].contains(name) { return true }
    if ["license", "licence", "authors", "copying", "changelog", "changes", "readme", "history",
        "notice", "contributing", "security", "funding", "code_of_conduct"].contains(stem),
       ["", "md", "markdown", "txt", "rst", "yml"].contains(file.pathExtension.lowercased()) { return true }
    return packageSourceExtensions.contains(file.pathExtension.lowercased())
}

extension SweepPlan {
    func rejectOtherLockfiles() throws {
        let projectURL = url.deletingLastPathComponent()
        for other in ["npm-shrinkwrap.json", "pnpm-lock.yaml", "yarn.lock", "bun.lock", "bun.lockb"] {
            if try sweepStat(projectURL.appendingPathComponent(other)) != nil {
                throw CleanupError.refused("有其他套件鎖檔，無法確認重裝方式")
            }
        }
    }
}
