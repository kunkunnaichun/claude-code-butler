import AppKit
import ButlerCore
import ButlerDesignSystem
import Foundation
import Observation

public struct AppPreferences: Codable, Sendable, Equatable {
    public var schemaVersion: Int
    public var selectedFamily: String
    public var selectedModel: String
    public var enable1M: Bool
    public var recentDirectories: [String]
    public var sessionLabels: [String: String]
    public var useDesktop: Bool?
    public var autoCheckUpdates: Bool
    public var modelPickerStyle: String
    public var panelAppearance: PanelAppearance
    public var skippedVersion: String?
    public var capsuleOriginX: Double?
    public var capsuleOriginY: Double?

    public init(
        schemaVersion: Int = DataSchema.currentVersion,
        selectedFamily: String = "auto",
        selectedModel: String = "claude-opus-5-5",
        enable1M: Bool = false,
        recentDirectories: [String] = [],
        sessionLabels: [String: String] = [:],
        autoCheckUpdates: Bool = true,
        modelPickerStyle: String = "legacy",
        panelAppearance: PanelAppearance = .liquid,
        skippedVersion: String? = nil,
        capsuleOriginX: Double? = nil,
        capsuleOriginY: Double? = nil
    ) {
        self.schemaVersion = schemaVersion
        self.selectedFamily = selectedFamily
        self.selectedModel = selectedModel
        self.enable1M = enable1M
        self.recentDirectories = recentDirectories
        self.sessionLabels = sessionLabels
        self.autoCheckUpdates = autoCheckUpdates
        self.modelPickerStyle = modelPickerStyle
        self.panelAppearance = panelAppearance
        self.skippedVersion = skippedVersion
        self.capsuleOriginX = capsuleOriginX
        self.capsuleOriginY = capsuleOriginY
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        schemaVersion = try c.decodeIfPresent(Int.self, forKey: .schemaVersion) ?? DataSchema.currentVersion
        selectedFamily = try c.decodeIfPresent(String.self, forKey: .selectedFamily) ?? "auto"
        selectedModel = try c.decodeIfPresent(String.self, forKey: .selectedModel) ?? "claude-opus-5-5"
        enable1M = try c.decodeIfPresent(Bool.self, forKey: .enable1M) ?? false
        recentDirectories = try c.decodeIfPresent([String].self, forKey: .recentDirectories) ?? []
        sessionLabels = try c.decodeIfPresent([String: String].self, forKey: .sessionLabels) ?? [:]
        useDesktop = try c.decodeIfPresent(Bool.self, forKey: .useDesktop)
        autoCheckUpdates = try c.decodeIfPresent(Bool.self, forKey: .autoCheckUpdates) ?? true
        modelPickerStyle = try c.decodeIfPresent(String.self, forKey: .modelPickerStyle) ?? "legacy"
        // Older files and unknown future appearance names keep the other preferences intact.
        panelAppearance = (try? c.decode(PanelAppearance.self, forKey: .panelAppearance)) ?? .liquid
        skippedVersion = try c.decodeIfPresent(String.self, forKey: .skippedVersion)
        capsuleOriginX = try c.decodeIfPresent(Double.self, forKey: .capsuleOriginX)
        capsuleOriginY = try c.decodeIfPresent(Double.self, forKey: .capsuleOriginY)
    }
}

public struct RouteBanBadge: Equatable, Sendable {
    public let badge: String
    public let detail: String
    public let isManual: Bool
}

public struct SafeguardsPayload: Sendable {
    public let routes: [RouteEntry]
    public let removed: [RemovedRoute]
    public let activeBans: [String: RouteBanBadge]
    public let selectedModelLabel: String
    public let enable1M: Bool
}

@MainActor
@Observable
public final class ButlerViewModel {
    public let config: AppConfig
    public let storagePaths: StoragePaths
    public var modelCatalog: ModelCatalog
    public let routeStore: RouteStore
    public let routeDiscovery: RouteDiscovery
    public var routeProber: RouteProber
    public let healthCache: HealthCacheStore
    public let updateCache: UpdateCacheStore
    public let usageReader: ClaudeUsageReader
    public let terminalAdapter: any TerminalAdapter
    public let remoteCatalogProvider: RemoteModelCatalogProvider

    public var preferences: AppPreferences
    public var dashboardReady = false
    var switchingDesktop = false
    var desktopMessage: String?
    var desktopSelected: Bool {
        preferences.useDesktop ?? (claudeExecutablePath == nil && ClaudeDesktop.path != nil)
    }

    func applyDesktop(_ action: DesktopAction) {
        guard !switchingDesktop, installProgress == nil else { return }
        switchingDesktop = true
        desktopMessage = nil
        Task {
            defer { switchingDesktop = false }
            do {
                try await ClaudeDesktop.apply(action)
                desktopMessage = "配置已应用。请在 Claude 中确认模型和连接。"
            } catch {
                desktopMessage = error.localizedDescription
            }
        }
    }


    public var resolvedRoutesByID: [String: ResolvedRoute] = [:]
    public var routes: [RouteEntry] = []
    public var removed: [RemovedRoute] = []
    public var manualBannedIDs: Set<String> = []
    public var fetchedRoutes = false
    public var verifyingRoutes = false
    public var isOffline = false
    public var isOpeningRoute = false
    public var routeError: String?
    private var pendingReload = false

    public var claudeUsage: ClaudeUsageSnapshot?
    public var usageReadFinished = false

    public var sessions: [TerminalSessionInfo] = []
    public var sessionsLoading = true
    public var sessionsMessage: String?

    public var availableUpdate: UpdateRelease?
    public var updateStatusMessage: String?
    public var checkingUpdates = false
    public var showUpdateSheet = false
    public var panelExpanded = false
    public var installProgress: String?
    public var installError: String?
    private var automaticUpdatePending = false

    public var claudeExecutablePath: String?
    public var activeSafeguards: SafeguardsPayload?
    public var showSettings = false

    public init(
        config: AppConfig = .current,
        storagePaths: StoragePaths = StoragePaths(),
        secretStore: any SecretStore = KeychainSecretStore(),
        terminalAdapter: any TerminalAdapter = TerminalAppAdapter()
    ) {
        self.config = config
        self.storagePaths = storagePaths
        try? storagePaths.ensureDirectories()
        let catalog = ModelCatalog.loadEffective(
            overrideURL: storagePaths.modelCatalogOverrideURL,
            cachedRemoteURL: storagePaths.remoteModelCatalogCacheURL
        ) ?? ModelCatalog(preferredProbeModels: ["claude-opus-5-6", "claude-sonnet-5-6", "claude-sonnet-4-6"], families: [])
        self.modelCatalog = catalog
        self.routeStore = RouteStore(paths: storagePaths, secretStore: secretStore)
        self.routeDiscovery = RouteDiscovery(paths: storagePaths, secretStore: secretStore)
        self.routeProber = RouteProber(modelCatalog: catalog)
        self.healthCache = HealthCacheStore(paths: storagePaths)
        self.updateCache = UpdateCacheStore(paths: storagePaths)
        self.usageReader = ClaudeUsageReader()
        self.terminalAdapter = terminalAdapter
        self.remoteCatalogProvider = RemoteModelCatalogProvider(
            repository: config.update.githubRepository,
            paths: storagePaths
        )
        self.preferences = Self.loadPreferences(from: storagePaths.settingsFileURL)
        self.manualBannedIDs = Set(routeStore.loadDocument().bans.keys)
        self.claudeExecutablePath = ClaudeLauncher.findExecutable()
        self.cleanupOldLaunchFiles()
    }

    public var activeModelOverride: String? {
        preferences.selectedFamily == "auto" ? nil : preferences.selectedModel
    }

    public var currentModelTriggerLabel: String {
        preferences.selectedFamily == "auto" ? "默认" : ModelCatalog.formatDisplayName(preferences.selectedModel)
    }

    public var recentDirectories: [String] {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        return preferences.recentDirectories
            .filter { $0 != home && FileManager.default.fileExists(atPath: $0) }
            .prefix(2)
            .map { $0 }
    }

    public var fontProfileSummary: String {
        FontPalette.status.summary
    }

    public func savePreferences() {
        preferences.schemaVersion = DataSchema.currentVersion
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? encoder.encode(preferences) else { return }
        let dir = storagePaths.settingsFileURL.deletingLastPathComponent()
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try? data.write(to: storagePaths.settingsFileURL, options: .atomic)
    }

    private static func loadPreferences(from url: URL) -> AppPreferences {
        guard let data = try? Data(contentsOf: url),
              let decoded = try? JSONDecoder().decode(AppPreferences.self, from: data) else {
            return AppPreferences()
        }
        return decoded
    }

    // MARK: - Routes & Verification

    public func refreshModelCatalog(force: Bool = false) async {
        // Respect local user override in Application Support/models.json.
        guard !FileManager.default.isReadableFile(atPath: storagePaths.modelCatalogOverrideURL.path) else {
            return
        }
        guard let fetched = await remoteCatalogProvider.refresh(force: force),
              fetched != modelCatalog else {
            return
        }
        modelCatalog = fetched
        routeProber = RouteProber(modelCatalog: fetched)
    }

    public func reloadRoutes(force: Bool) async {
        if verifyingRoutes {
            pendingReload = true
            return
        }
        verifyingRoutes = true
        claudeExecutablePath = ClaudeLauncher.findExecutable()
        manualBannedIDs = Set(routeStore.loadDocument().bans.keys)

        let discovery = routeDiscovery
        let prober = routeProber
        let cache = healthCache
        let discovered = await Task.detached(priority: .utility) {
            discovery.loadRoutes()
        }.value

        resolvedRoutesByID = Dictionary(uniqueKeysWithValues: discovered.map { ($0.id, $0) })

        if discovered.isEmpty {
            routes = []
            removed = []
            isOffline = false
            routeError = nil
            fetchedRoutes = true
            verifyingRoutes = false
        } else {
            let report = await prober.verifyRoutes(discovered, cacheStore: cache, force: force, deep: false)
            routes = report.routes
            removed = report.removed
            isOffline = report.isOffline
            routeError = nil
            fetchedRoutes = true
            verifyingRoutes = false
        }

        if pendingReload {
            pendingReload = false
            await reloadRoutes(force: false)
        }
    }

    public func activeBanMap() -> [String: RouteBanBadge] {
        Dictionary(uniqueKeysWithValues: routes.compactMap { route in
            banInfo(for: route).map { (route.id, $0) }
        })
    }

    public func banInfo(for route: RouteEntry) -> RouteBanBadge? {
        if manualBannedIDs.contains(route.id) {
            return RouteBanBadge(badge: "已屏蔽", detail: "已手动屏蔽（右键可恢复）", isManual: true)
        }
        let targetModel = (activeModelOverride ?? route.model).trimmingCharacters(in: .whitespacesAndNewlines)
        let isAuto = activeModelOverride == nil
        if !targetModel.isEmpty {
            if let reason = route.modelErrors[targetModel] {
                let modelText = ModelCatalog.formatDisplayName(targetModel)
                let prefix = isAuto ? "默认模型 \(modelText) 不可用：" : "不支持 \(modelText)："
                return RouteBanBadge(badge: conciseBanBadge(for: reason, isAuto: isAuto), detail: prefix + reason, isManual: false)
            }
            if !route.supportedModels.isEmpty && !route.supportedModels.contains(targetModel) {
                let modelText = ModelCatalog.formatDisplayName(targetModel)
                return RouteBanBadge(
                    badge: isAuto ? "需选模型" : "不支持",
                    detail: isAuto ? "默认模型 \(modelText) 当前不可用" : "不支持 \(modelText)",
                    isManual: false
                )
            }
        }
        let needs1M = preferences.enable1M || targetModel.localizedCaseInsensitiveContains("[1m]")
        if needs1M && !route.supports1M {
            let reason = route.reason1M.isEmpty ? "暂不支持 1M 上下文" : route.reason1M
            return RouteBanBadge(badge: "无 1M", detail: reason, isManual: false)
        }
        return nil
    }

    private func conciseBanBadge(for reason: String, isAuto: Bool) -> String {
        if reason.contains("1M") { return "无 1M" }
        if reason.contains("繁忙") || reason.localizedCaseInsensitiveContains("busy") { return "渠道忙" }
        if reason.contains("超时") { return "超时" }
        if reason.contains("不支持") || reason.contains("受限") || reason.contains("模型") {
            return isAuto ? "需选模型" : "不支持"
        }
        if reason.contains("无可用渠道") || reason.contains("503") { return "无渠道" }
        return "不可用"
    }

    public func toggleManualBan(for route: RouteEntry) {
        if manualBannedIDs.contains(route.id) {
            manualBannedIDs.remove(route.id)
            try? routeStore.clearBan(routeID: route.id)
        } else {
            manualBannedIDs.insert(route.id)
            try? routeStore.setBan(RouteBan(routeID: route.id, reason: "手动屏蔽"))
        }
    }

    public func deleteManagedRoute(id: String) async {
        if (try? DesktopProfiles().status().routeID) == id {
            routeError = "请先在桌面面板切换线路或恢复原配置，再删除此线路。"
            return
        }
        try? routeStore.deleteManagedRoute(id: id)
        await reloadRoutes(force: false)
    }

    public func renameRoute(id: String, newName: String) async {
        let trimmed = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        try? routeStore.setMetadataOverride(RouteMetadataOverride(name: trimmed), forRouteID: id)
        await reloadRoutes(force: false)
    }

    public func importCandidate(_ candidate: ProbedRouteCandidate, displayName: String) async -> (ok: Bool, message: String) {
        do {
            let record = try routeStore.upsertManagedRoute(
                baseURL: candidate.baseURL,
                secret: candidate.key,
                name: displayName,
                topUpURL: candidate.topUpURL,
                model: candidate.suggestedModel
            )
            // Immediately passive-probe to refresh health cache for the new route.
            let creds = RouteCredentials(baseURL: record.baseURL, authToken: candidate.key, model: record.model)
            let resolved = ResolvedRoute(
                entry: RouteEntry(
                    id: record.id,
                    name: record.name,
                    host: record.host,
                    baseURL: record.baseURL,
                    topUpURL: record.topUpURL,
                    model: record.model,
                    source: .managed
                ),
                credentials: creds
            )
            let outcome = await routeProber.probePassive(resolved)
            var cached = healthCache.load() ?? HealthCacheDocument(checkedAt: .now, results: [:])
            if outcome.networkSeen || outcome.health.ok || cached.results[record.id] == nil {
                cached.results[record.id] = outcome.health
                cached.checkedAt = .now
                try? healthCache.save(cached)
            }
            await reloadRoutes(force: false)
            if outcome.health.ok {
                return (true, "已安全写入 Keychain 并加入路线（\(record.name)）")
            }
            return (true, "已保存「\(record.name)」，当前状态：\(outcome.health.reason)")
        } catch {
            return (false, "保存失败：无法写入 Keychain 或配置目录")
        }
    }

    public func launch(_ route: RouteEntry, continueSession: Bool = false, directory: String? = nil) {
        guard banInfo(for: route) == nil else { return }
        guard let resolved = resolvedRoutesByID[route.id] else {
            routeError = "路线凭证已失效，请点击刷新重试。"
            return
        }
        guard let executable = ClaudeLauncher.findExecutable() else {
            routeError = "未找到 claude CLI，请先安装 Claude Code。"
            return
        }
        isOpeningRoute = true
        routeError = nil
        let model = activeModelOverride
        let use1M = preferences.enable1M
        let launchTempDir = storagePaths.cachesDirectory.appendingPathComponent("launch-sessions", isDirectory: true)
        let adapter = terminalAdapter

        Task {
            do {
                let prepared = try ClaudeLauncher.prepareLaunch(
                    executablePath: executable,
                    route: resolved,
                    modelOverride: model,
                    enable1M: use1M,
                    continueSession: continueSession,
                    workingDirectory: directory,
                    tempDirectory: launchTempDir
                )
                let ok = await adapter.launch(prepared.request)
                if !ok {
                    routeError = "无法打开 Terminal，请在「系统设置 → 隐私与安全性 → 自动化」中允许控制终端。"
                }
            } catch {
                routeError = "生成临时启动配置失败，请检查缓存目录权限。"
            }
            isOpeningRoute = false
        }
    }

    public func chooseFolderAndLaunch(_ route: RouteEntry) {
        guard banInfo(for: route) == nil else { return }
        let chooser = NSOpenPanel()
        chooser.canChooseFiles = false
        chooser.canChooseDirectories = true
        chooser.allowsMultipleSelection = false
        chooser.prompt = "在此目录启动"
        NSApp.activate(ignoringOtherApps: true)
        if chooser.runModal() == .OK, let url = chooser.url {
            recordRecentDirectory(url.path)
            launch(route, directory: url.path)
        }
    }

    public func recordRecentDirectory(_ path: String) {
        let normalized = (path as NSString).standardizingPath
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        guard !normalized.isEmpty, normalized != home,
              FileManager.default.fileExists(atPath: normalized) else { return }
        var list = preferences.recentDirectories.filter { $0 != normalized }
        list.insert(normalized, at: 0)
        preferences.recentDirectories = Array(list.prefix(2))
        savePreferences()
    }

    // MARK: - Usage & Sessions

    public func refreshUsage() async {
        let reader = usageReader
        let folder = storagePaths.claudeProjectsDirectory
        let snapshot = await Task.detached(priority: .utility) {
            reader.read(now: .now, folder: folder)
        }.value
        claudeUsage = snapshot
        usageReadFinished = true
    }

    public func refreshSessions() async {
        let found = await terminalAdapter.discoverSessions()
        sessions = found
        sessionsLoading = false
        if preferences.recentDirectories.isEmpty {
            for dir in found.compactMap(\.workingDirectory) {
                recordRecentDirectory(dir)
            }
        }
    }

    public func focusSession(_ session: TerminalSessionInfo) async {
        sessionsMessage = nil
        let ok = await terminalAdapter.focusSession(session)
        if !ok {
            sessionsMessage = "切换失败，请确认标签页仍打开并已授权控制 Terminal。"
        }
    }

    public func setSessionLabel(_ label: String, for sessionID: String) {
        let trimmed = label.trimmingCharacters(in: .whitespacesAndNewlines)
        preferences.sessionLabels[sessionID] = trimmed.isEmpty ? nil : trimmed
        savePreferences()
    }

    // MARK: - Updates

    public func checkForUpdates(manual: Bool = false) async {
        if !manual && !preferences.autoCheckUpdates { return }
        guard !checkingUpdates, installProgress == nil else { return }
        checkingUpdates = true
        automaticUpdatePending = false
        installError = nil
        let provider = GitHubReleaseUpdateProvider(
            config: config.update,
            cacheStore: updateCache,
            skippedVersion: manual ? nil : preferences.skippedVersion
        )
        let outcome = await provider.checkForUpdates(currentVersion: config.shortVersion)
        switch outcome {
        case .notConfigured:
            availableUpdate = nil
            updateStatusMessage = manual ? "尚未配置更新仓库" : nil
        case .upToDate:
            availableUpdate = nil
            updateStatusMessage = manual ? "当前已是最新版本（v\(config.shortVersion)）" : nil
        case .updateAvailable(let release):
            availableUpdate = release
            updateStatusMessage = "发现新版本 v\(release.version)"
            if manual { showUpdateSheet = true }
            else { automaticUpdatePending = true }
        case .failed(let message):
            updateStatusMessage = manual ? message : nil
        }
        checkingUpdates = false
        await resumeAutomaticUpdate()
    }

    private var mayRestartAutomatically: Bool {
        preferences.autoCheckUpdates && !switchingDesktop && !panelExpanded && !showUpdateSheet && !showSettings
    }

    public func resumeAutomaticUpdate() async {
        guard automaticUpdatePending, mayRestartAutomatically else { return }
        await installUpdate(automatic: true)
    }

    public func installUpdate(automatic: Bool = false) async {
        guard let release = availableUpdate, installProgress == nil, !switchingDesktop, !checkingUpdates else { return }
        automaticUpdatePending = false
        installError = nil
        installProgress = "下载并验证中…"
        updateStatusMessage = installProgress
        do {
            let prepared = try await AppUpdater.prepare(version: release.version,
                current: config.shortVersion, target: Bundle.main.bundleURL)
            if automatic && !mayRestartAutomatically {
                prepared.discard()
                automaticUpdatePending = preferences.autoCheckUpdates
                installProgress = nil
                updateStatusMessage = automaticUpdatePending ? "收起面板后自动更新" : "已暂停自动更新"
                return
            }
            installProgress = "正在重启…"
            updateStatusMessage = installProgress
            try await Task.detached(priority: .userInitiated) { try prepared.install() }.value
            NSApplication.shared.terminate(nil)
        } catch {
            installProgress = nil
            installError = error.localizedDescription
            updateStatusMessage = "更新失败：" + error.localizedDescription
        }
    }

    public func skipAvailableUpdate() {
        guard let release = availableUpdate else { return }
        guard installProgress == nil else { return }
        automaticUpdatePending = false
        preferences.skippedVersion = release.version
        savePreferences()
        availableUpdate = nil
        showUpdateSheet = false
        updateStatusMessage = "已跳过 v\(release.version)"
    }

    public func openReleaseDownload() {
        guard let release = availableUpdate else { return }
        NSWorkspace.shared.open(release.archiveURL ?? release.htmlURL)
        showUpdateSheet = false
    }

    public func openDataFolder() {
        NSWorkspace.shared.open(storagePaths.applicationSupportDirectory)
    }

    private func cleanupOldLaunchFiles() {
        let dir = storagePaths.cachesDirectory.appendingPathComponent("launch-sessions", isDirectory: true)
        guard let items = try? FileManager.default.contentsOfDirectory(
            at: dir,
            includingPropertiesForKeys: [.contentModificationDateKey]
        ) else { return }
        let cutoff = Date().addingTimeInterval(-3600)
        for item in items {
            if let date = (try? item.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate,
               date < cutoff {
                try? FileManager.default.removeItem(at: item)
            }
        }
    }
}

public func compactCount(_ value: Int) -> String {
    if value >= 1_000_000_000 { return String(format: "%.1fB", Double(value) / 1_000_000_000) }
    if value >= 1_000_000 { return String(format: "%.1fM", Double(value) / 1_000_000) }
    if value >= 1_000 { return String(format: "%.1fK", Double(value) / 1_000) }
    return value.formatted()
}
