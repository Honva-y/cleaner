import Foundation

/// 确认时冻结清单，避免搜索或列表更新改变本次卸载范围。
public struct UninstallBatch: Identifiable, Sendable {
    public let id = UUID()
    public let apps: [InstalledApp]

    public init(_ selected: [InstalledApp]) {
        var seen = Set<URL>()
        apps = selected.filter { seen.insert($0.id).inserted }
    }

    public struct Result: Sendable {
        public fileprivate(set) var removed = Set<URL>()
        public fileprivate(set) var failures = [CleanFailure]()
    }

    @MainActor
    public func run(_ remove: (InstalledApp) async throws -> CleanReport) async -> Result {
        var result = Result()
        for app in apps {
            if Task.isCancelled { break }
            do {
                let report = try await remove(app)
                result.removed.insert(app.id)
                result.failures.append(contentsOf: report.failures)
            } catch {
                result.failures.append(CleanFailure(path: app.url.path, reason: error.localizedDescription))
            }
        }
        return result
    }
}
