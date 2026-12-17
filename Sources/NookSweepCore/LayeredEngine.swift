import Foundation

struct SweepActivity: Sendable {
    var processes: Set<String> { didSet { tools = Self.detectTools(processes) } }
    private let openPaths: [String]
    private var tools: Set<String>

    init(processes: Set<String> = [], openPaths: Set<String> = []) {
        self.processes = processes
        self.openPaths = openPaths.map(Self.key).sorted()
        tools = Self.detectTools(processes)
    }

    private static func detectTools(_ processes: Set<String>) -> Set<String> {
        Set(processes.compactMap {
            AIProcessActivity.toolID(processName: ($0 as NSString).lastPathComponent, executablePath: $0)
        })
    }

    func usesAI(_ item: CleanupItem, manual: Bool) -> Bool {
        guard let tool = item.aiToolID, !(manual && item.category == .aiWorktrees) else { return false }
        return tools.contains(tool)
    }

    private static func key(_ raw: String) -> String {
        let path = raw.folding(options: .caseInsensitive, locale: Locale(identifier: "en_US_POSIX"))
        return path.hasPrefix("/private/var/") || path.hasPrefix("/private/tmp/") ? String(path.dropFirst(8)) : path
    }

    static func current() throws -> Self {
        let names = try sweepCommand("/bin/ps", ["-ax", "-o", "comm="])
        let files = try sweepCommand("/usr/sbin/lsof", ["-nP", "-F0n"], environment: ["LC_ALL": "en_US.UTF-8"])
        guard !names.isEmpty, files.starts(with: "p"), files.contains("\0n/") else {
            throw CleanupError.refused("無法確認執行中程序或開啟的檔案")
        }
        return Self(processes: Set(names.split(separator: "\n").map { $0.lowercased() }),
                    openPaths: Set(files.split(separator: "\0").compactMap {
                        $0.hasPrefix("n/") ? String($0.dropFirst()).lowercased() : nil
                    }))
    }

    func busy(_ plan: SweepPlan) -> Bool {
        let patterns = plan.kind.processes
        if processes.contains(where: { command in
            let executable = (command as NSString).lastPathComponent.lowercased()
            return patterns.contains { executable == $0 || executable.hasPrefix($0 + " ") ||
                command.lowercased().contains("/" + $0 + ".app/") }
        }) { return true }
        return busy(paths: [plan.url] + plan.guards + [plan.project].compactMap { $0 })
    }

    func busy(paths: [URL]) -> Bool {
        func first(atLeast key: String) -> String? {
            var low = 0, high = openPaths.count
            while low < high {
                let mid = low + (high - low) / 2
                if openPaths[mid] < key { low = mid + 1 } else { high = mid }
            }
            return low == openPaths.count ? nil : openPaths[low]
        }
        return paths.contains {
            let root = Self.key($0.path)
            return first(atLeast: root) == root || first(atLeast: root + "/")?.hasPrefix(root + "/") == true
        }
    }
}

// Fixed system executables only, no shell, inherited search paths or workspace environment.
func sweepCommand(_ executable: String, _ arguments: [String], directory: URL = URL(fileURLWithPath: "/"),
                  environment: [String: String] = [:]) throws -> String {
    try Task.checkCancellation()
    let task = Process()
    task.executableURL = URL(fileURLWithPath: executable)
    task.arguments = arguments
    task.currentDirectoryURL = directory
    task.environment = ["PATH": "/usr/bin:/bin:/usr/sbin:/sbin", "LC_ALL": "C"].merging(environment) { _, new in new }
    let pipe = Pipe()
    task.standardOutput = pipe
    task.standardError = pipe
    task.standardInput = FileHandle.nullDevice
    try task.run()
    let data = pipe.fileHandleForReading.readDataToEndOfFile()
    task.waitUntilExit()
    try Task.checkCancellation()
    guard task.terminationStatus == 0, let result = String(data: data, encoding: .utf8),
          !result.contains("lsof:"), !result.contains("warning: "), !result.contains("fatal: ") else {
        throw CleanupError.refused("無法完整檢查 \(executable)，已保留")
    }
    return result
}

enum SweepKind {
    case chrome, idea, derived, gradle, npm, pip, uv, maven, modules, larkCache, log, update, release, archive, iosCache, androidCache
    var tier: SweepTier {
        switch self {
        case .modules: .advanced
        case .larkCache, .log, .update: .lark
        case .release, .archive, .iosCache, .androidCache: .review
        default: .priority
        }
    }
    var processes: [String] {
        switch self {
        case .chrome: ["google chrome", "chrome", "chromium"]
        case .idea: ["idea", "intellij idea", "idea64", "fsnotifier"]
        case .derived: ["xcode", "xcodebuild", "swift-build", "swift-frontend", "xcbuildservice"]
        case .gradle: ["gradle", "gradlew", "java", "android studio"]
        case .npm: ["npm", "npx", "pnpm", "yarn"]
        case .pip: ["pip", "pip3"]
        case .uv: ["uv", "uvx"]
        case .maven: ["mvn", "mvnw", "java"]
        case .modules: ["npm", "npx", "pnpm", "yarn", "bun"]
        case .larkCache, .log, .update: ["lark", "larksuite", "larkinternational", "feishu", "darwin-updater"]
        case .iosCache: ["simulator", "simulatortrampoline", "launchd_sim", "simctl", "xcode"]
        case .androidCache: ["emulator", "qemu-system-aarch64", "qemu-system-x86_64", "android studio"]
        case .release, .archive: ["xcode", "xcodebuild", "java", "gradle", "android studio", "fastlane"]
        }
    }
}

struct SweepPlan {
    let url: URL
    let kind: SweepKind
    let title: String
    var project: URL? = nil
    var guards: [URL] = []
    var splitMaven = false
}

private struct Ticket {
    let plan: SweepPlan
    let measurement: Measurement
}

public actor LayeredEngine: LayeredCleaning {
    private let home: URL
    private let applications: URL
    private let activity: @Sendable () throws -> SweepActivity
    private let trashOperation: @Sendable (URL) throws -> URL
    private(set) var indexes = Set<URL>()
    private(set) var lastActivity: SweepActivity?
    private(set) var inspectedCount = 0
    private var tickets: [UUID: Ticket] = [:]

    public init() {
        self.init(home: FileManager.default.homeDirectoryForCurrentUser,
                  applications: URL(fileURLWithPath: "/Applications"),
                  activity: SweepActivity.current, trashOperation: systemTrash)
    }

    init(home: URL, applications: URL? = nil, activity: @escaping @Sendable () throws -> SweepActivity,
         trashOperation: @escaping @Sendable (URL) throws -> URL) {
        self.home = home
        self.applications = applications ?? home.appendingPathComponent("Applications")
        self.activity = activity
        self.trashOperation = trashOperation
    }

    public func preview(scope: SweepScope, progress: @Sendable (ScanProgress) -> Void = { _ in }) throws -> SweepPreview {
        tickets.removeAll()
        try Task.checkCancellation()
        let catalog = SweepCatalog(home: home, applications: applications)
        try catalog.collect(scope, progress: progress)
        indexes = catalog.indexes
        var items = catalog.preserved
        var next: [UUID: Ticket] = [:]
        let snapshot: SweepActivity?
        do { snapshot = try activity() }
        catch { snapshot = nil; catalog.warnings.append(error.localizedDescription) }
        var count = 0
        let git = SweepGit()
        var pending = Array(catalog.plans.reversed())
        while let plan = pending.popLast() {
            try Task.checkCancellation()
            progress(ScanProgress(path: plan.url.path, fileCount: count))
            var value: Measurement?
            let state: ItemState
            do {
                guard let snapshot else { throw CleanupError.refused("無法確認程序與開檔狀態") }
                let result = try plan.inspect(git: git, indexFound: { location in
                    if [.modules, .maven].contains(plan.kind) { indexes.insert(location.standardizedFileURL) }
                }) {
                    progress(ScanProgress(path: plan.url.path, fileCount: count + $0))
                }
                value = result
                count += result.fileCount
                state = snapshot.busy(plan) ? .running : plan.state(result)
            } catch is CancellationError { throw CancellationError() }
            catch { state = .blocked(error.localizedDescription) }
            try Task.checkCancellation()
            if value == nil, snapshot != nil, let children = try plan.mavenChildren() {
                pending.append(contentsOf: children.reversed())
                continue
            }
            let retained = value == nil && !plan.guidance.isEmpty ? retainedSize(plan.url, excluding: []) : nil
            let detail = state.reason.map { [$0, plan.guidance].filter { !$0.isEmpty }.joined(separator: " ") } ?? plan.explanation
            var item = SweepCandidate(url: plan.url, title: plan.title, tier: plan.kind.tier,
                bytes: value?.bytes ?? retained, state: state, detail: detail)
            item.kind = plan.kind
            item.measurement = value
            if item.isEligible, let value { next[item.id] = Ticket(plan: plan, measurement: value) }
            items.append(item)
        }
        try Task.checkCancellation()
        lastActivity = snapshot
        inspectedCount = count
        tickets = next
        return SweepPreview(items: items.sorted { ($0.bytes ?? 0) > ($1.bytes ?? 0) }, warnings: catalog.warnings)
    }

    public func move(ids: Set<UUID>, confirmedReview: Bool) -> CleanupReport {
        consume(ids: ids, confirmedReview: confirmedReview, centerReviews: nil)
    }

    func moveFromCenter(ids: Set<UUID>, reviewed: Set<UUID>) -> CleanupReport {
        consume(ids: ids, confirmedReview: false, centerReviews: reviewed)
    }

    private func consume(ids: Set<UUID>, confirmedReview: Bool, centerReviews: Set<UUID>?) -> CleanupReport {
        let required = ids.filter { tickets[$0]?.plan.kind.tier != .priority }
        let selected = ids.compactMap { tickets[$0] }.sorted { $0.plan.url.path < $1.plan.url.path }
        tickets.removeAll()
        guard let tier = selected.first?.plan.kind.tier, selected.count == ids.count,
              centerReviews.map({ $0 == required }) ??
                (selected.allSatisfy({ $0.plan.kind.tier == tier }) && (tier != .review || confirmedReview)),
              !sweepOverlap(selected.map(\.plan.url)) else {
            return CleanupReport(moved: [], failures: ["選取已失效、跨層、路徑重疊或尚未覆核，請重新掃描"])
        }
        var moved: [TrashedItem] = []
        var failures: [String] = []
        for ticket in selected {
            let plan = ticket.plan
            do {
                try Task.checkCancellation()
                guard try !activity().busy(plan) else { throw CleanupError.refused("程序或檔案使用中") }
                let before = try plan.pathStamp()
                let git = SweepGit()
                let current = try plan.inspect(git: git) { _ in }
                guard current == ticket.measurement, plan.state(current) == .eligible else {
                    throw CleanupError.refused("預覽後內容、權限或關聯資料已改變")
                }
                try Task.checkCancellation()
                guard try !activity().busy(plan) else { throw CleanupError.refused("重驗期間程序或檔案已開始使用") }
                try Task.checkCancellation()
                try plan.recheckAfterActivity(current, git: git)
                guard try plan.pathStamp() == before else { throw CleanupError.refused("重驗期間路徑或關聯檔案已變更") }
                try Task.checkCancellation()
                moved.append(TrashedItem(originalURL: plan.url, trashURL: try trashOperation(plan.url), bytes: current.bytes))
            } catch { failures.append("\(plan.url.path) — \(error.localizedDescription)") }
        }
        return CleanupReport(moved: moved, failures: failures)
    }
}

func sweepOverlap(_ urls: [URL]) -> Bool {
    let paths = urls.map(CenterMerge.key)
        .sorted { $0.lexicographicallyPrecedes($1) }
    return zip(paths, paths.dropFirst()).contains { $1.starts(with: $0) }
}
