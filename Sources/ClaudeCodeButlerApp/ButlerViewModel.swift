import AppKit
import ButlerCore
import ButlerDesignSystem
import Foundation
import Observation

private struct RecoverableTheme: Decodable {
    let value: SavedTheme?
    init(from decoder: Decoder) throws { value = try? SavedTheme(from: decoder) }
}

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
    var entryLocation: EntryLocation = .both
    var iconChoice = "auto"
    var quotaDisplay: QuotaDisplay = .remaining
    var balanceAlerts: [String: BalanceAlert] = [:]
    var balanceConfigs: [String: BalanceConfig] = [:]
    var pricing = UsagePricing()
    var showQuota = true
    var showActivity = false
    var themes: [SavedTheme] = []
    var activeThemeID: UUID?
    var activeTheme: SavedTheme? {
        guard let activeThemeID else { return nil }
        return themes.first { $0.id == activeThemeID && $0.package.base == panelAppearance }
    }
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
        quotaDisplay = (try? c.decode(QuotaDisplay.self, forKey: .quotaDisplay)) ?? .remaining
        balanceAlerts = (try? c.decode([String: BalanceAlert].self, forKey: .balanceAlerts)) ?? [:]
        balanceConfigs = (try? c.decode([String: BalanceConfig].self, forKey: .balanceConfigs)) ?? [:]
        pricing = (try? c.decode(UsagePricing.self, forKey: .pricing)) ?? UsagePricing()
        showActivity = (try? c.decode(Bool.self, forKey: .showActivity)) ?? false
        showQuota = (try? c.decode(Bool.self, forKey: .showQuota)) ?? true
        entryLocation = (try? c.decode(EntryLocation.self, forKey: .entryLocation)) ?? .menu
        if let id = try? c.decode(String.self, forKey: .iconChoice),
           SeasonalIcon.choices.contains(where: { $0.0 == id }) { iconChoice = id }
        panelAppearance = (try? c.decode(PanelAppearance.self, forKey: .panelAppearance)) ?? .liquid
        var seen = Set<UUID>()
        themes = ((try? c.decode([RecoverableTheme].self, forKey: .themes)) ?? []).compactMap(\.value).filter {
            (try? $0.package.validate()) != nil && seen.insert($0.id).inserted
        }
        activeThemeID = try? c.decode(UUID.self, forKey: .activeThemeID)
        if !themes.contains(where: { $0.id == activeThemeID && $0.package.base == panelAppearance }) {
            activeThemeID = nil
        }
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
    var showQuotaExample = false
    public var dashboardReady = false
    var switchingDesktop = false
    var desktopMessage: String?
    var desktopFailed = false
    var desktopSelected: Bool {
        preferences.useDesktop ?? (claudeExecutablePath == nil && ClaudeDesktop.path != nil)
    }

    func applyDesktop(_ action: DesktopAction) {
        guard !switchingDesktop, installProgress == nil else { return }
        switchingDesktop = true
        desktopMessage = nil
        desktopFailed = false
        Task {
            defer { switchingDesktop = false }
            do {
                try await ClaudeDesktop.apply(action)
                desktopMessage = L("配置已应用。请在 Claude 中确认模型和连接。", "Profile applied. Check the model and connection in Claude.")
            } catch {
                desktopFailed = true
                desktopMessage = error.localizedDescription
            }
        }
    }


    private var alertDeliveryFailed: Set<String> = []
    @ObservationIgnored var sendBalanceAlert: @MainActor (RouteEntry, BalanceAlert) async throws -> Void = BalanceNotifications.post

    func alertWarning(_ id: String) -> String? {
        guard let rule = preferences.balanceAlerts[id] else { return nil }
        if alertDeliveryFailed.contains(id) {
            return L("通知发送失败，请检查系统通知权限。", "Notification failed. Check system permissions.")
        }
        guard let snapshot = balances[id] else { return nil }
        guard let amount = snapshot.amounts.first(where: rule.matches) else {
            return L("余额单位或类型已变，请重新设置提醒。", "Balance type or unit changed. Edit the alert.")
        }
        return amount.value < rule.threshold ? L("余额低于提醒阈值", "Below alert threshold") : nil
    }

    func setBalanceAlert(_ rule: BalanceAlert?, for id: String) throws {
        var updated = preferences
        if var rule {
            guard rule.threshold > 0, balances[id]?.amounts.contains(where: rule.matches) == true,
                  preferences.balanceConfigs[id] != nil else { throw BalanceIssue.changed }
            if let old = updated.balanceAlerts[id], old.unit == rule.unit, old.scope == rule.scope,
               old.threshold == rule.threshold { rule.notified = old.notified }
            updated.balanceAlerts[id] = rule
        } else { updated.balanceAlerts[id] = nil }
        try persist(updated)
        preferences = updated
        alertDeliveryFailed.remove(id)
    }

    private func evaluateBalanceAlert(_ route: RouteEntry, amounts: [BalanceAmount]) async {
        let id = route.id
        guard var rule = preferences.balanceAlerts[id], let amount = amounts.first(where: rule.matches),
              !manualBannedIDs.contains(id) else { return }
        let low = amount.value < rule.threshold
        if !low { alertDeliveryFailed.remove(id) }
        guard low != rule.notified else { return }
        do {
            if low { try await sendBalanceAlert(route, rule) }
            guard preferences.balanceAlerts[id] == rule, balances[id]?.amounts == amounts else { return }
            rule.notified = low
            var updated = preferences
            updated.balanceAlerts[id] = rule
            try persist(updated)
            preferences = updated
            alertDeliveryFailed.remove(id)
        } catch {
            if !Task.isCancelled { alertDeliveryFailed.insert(id) }
        }
    }

    var balanceRoute: RouteEntry?
    private(set) var balanceFailures: [String: BalanceIssue] = [:]
    private(set) var balanceBusy: Set<String> = []
    @ObservationIgnored private var balanceWorkers: [String: Task<Void, Never>] = [:]
    @ObservationIgnored private var balanceClient: (any HTTPClient)?

    func balanceHelp(_ route: RouteEntry) -> String {
        var lines = [balances[route.id]?.summary ?? route.balanceHint]
        if let warning = alertWarning(route.id) { lines.append(warning) }
        if balanceBusy.contains(route.id) { lines.append(L("查询中…", "Checking…")) }
        else if let issue = balanceFailures[route.id] {
            lines.append(L("刷新失败 · ", "Refresh failed · ") + (issue.errorDescription ?? ""))
        }
        if let config = preferences.balanceConfigs[route.id], config.interval > 0 {
            lines.append(manualBannedIDs.contains(route.id) ? L("自动查询已暂停", "Auto-check paused") :
                L("每 \(config.interval) 分钟自动查询", "Auto-check every \(config.interval) min"))
        }
        return lines.joined(separator: "\n")
    }

    func enableBalanceScheduling(client: any HTTPClient = BalanceTransport()) {
        balanceClient = client
        syncBalanceWorkers()
    }

    func stopBalanceScheduling() {
        balanceClient = nil
        for worker in balanceWorkers.values { worker.cancel() }
        balanceWorkers.removeAll()
    }

    func disableAutoBalance(_ id: String) throws {
        guard var config = preferences.balanceConfigs[id] else { return }
        config.refreshMinutes = nil
        config.refreshOrigin = nil
        var updated = preferences
        updated.balanceConfigs[id] = config
        do { try persist(updated) } catch { throw BalanceIssue.save }
        preferences = updated
        balanceFailures[id] = nil
        syncBalanceWorkers(reset: id)
    }

    private func scheduledConfig(_ route: RouteEntry) -> BalanceConfig? {
        guard !manualBannedIDs.contains(route.id),
              routes.contains(where: { $0.id == route.id && $0.baseURL == route.baseURL }),
              let config = preferences.balanceConfigs[route.id], config.interval > 0,
              let origin = try? config.origin(route.baseURL), origin == config.refreshOrigin,
              resolvedRoutesByID[route.id]?.credentials.baseURL == route.baseURL else { return nil }
        return config
    }

    private func syncBalanceWorkers(reset: String? = nil) {
        guard let balanceClient else { return }
        let eligible = routes.filter { scheduledConfig($0) != nil }
        for id in Array(balanceWorkers.keys) where id == reset || !eligible.contains(where: { $0.id == id }) {
            balanceWorkers.removeValue(forKey: id)?.cancel()
        }
        for route in eligible where balanceWorkers[route.id] == nil {
            let id = route.id
            balanceWorkers[id] = Task { [weak self] in
                var attempted: Date?
                while !Task.isCancelled, let current = self?.resolvedRoutesByID[id]?.entry,
                      let config = self?.scheduledConfig(current) {
                    let last = max(attempted ?? .distantPast, self?.balances[id]?.checked ?? .distantPast)
                    let seconds = TimeInterval(config.interval * 60)
                    let delay = min(seconds, seconds + last.timeIntervalSinceNow)
                    if delay > 0 {
                        do { try await Task.sleep(for: .seconds(delay)) } catch { return }
                        continue
                    }
                    await self?.refreshBalance(current, client: balanceClient)
                    attempted = .now
                }
            }
        }
    }

    func refreshBalance(_ route: RouteEntry, client: any HTTPClient = BalanceTransport()) async {
        guard let config = scheduledConfig(route), !balanceBusy.contains(route.id) else { return }
        do { try await queryBalance(route, config: config, client: client, background: true) }
        catch {
            guard !Task.isCancelled, scheduledConfig(route) == config else { return }
            balanceFailures[route.id] = error as? BalanceIssue ?? .network
        }
    }

    private(set) var balances: [String: BalanceSnapshot] = [:]
    public var resolvedRoutesByID: [String: ResolvedRoute] = [:] {
        didSet {
            for id in Set(balances.keys).union(balanceFailures.keys) where oldValue[id]?.credentials != resolvedRoutesByID[id]?.credentials {
                balances[id] = nil
                balanceFailures[id] = nil
            }
        }
    }

    func clearBalance(_ id: String) throws {
        var updated = preferences
        updated.balanceConfigs[id] = nil
        updated.balanceAlerts[id] = nil
        do { try persist(updated) } catch { throw BalanceIssue.save }
        preferences = updated
        balances[id] = nil
        alertDeliveryFailed.remove(id)
        balanceFailures[id] = nil
        syncBalanceWorkers(reset: id)
    }

    func queryBalance(_ route: RouteEntry, config: BalanceConfig,
                      client: any HTTPClient = BalanceTransport(), background: Bool = false) async throws {
        guard balanceBusy.insert(route.id).inserted else { throw BalanceIssue.changed }
        defer { balanceBusy.remove(route.id) }
        var config = config
        config.refreshOrigin = config.interval > 0 ? try config.origin(route.baseURL) : nil
        let original = preferences.balanceConfigs[route.id]
        guard let credentials = resolvedRoutesByID[route.id]?.credentials,
              credentials.baseURL == route.baseURL else { throw BalanceIssue.changed }
        try Task.checkCancellation()
        var scale: BalanceConfig.QuotaScale?
        if config.provider == .gateway && config.gateway != .sub2API {
            scale = try await config.detectScale(base: route.baseURL, client: client)
            try Task.checkCancellation()
            guard resolvedRoutesByID[route.id]?.credentials == credentials,
                  preferences.balanceConfigs[route.id] == original else { throw BalanceIssue.changed }
            if config.gateway == .newAPI && scale == nil { throw BalanceIssue.unsupported }
            config.gateway = scale == nil ? .sub2API : .newAPI
        }
        let request = try config.request(credentials)
        let response: HTTPResponseData
        do { response = try await client.send(request) }
        catch BalanceIssue.status(404) where config.provider == .gateway { throw BalanceIssue.unsupported }
        try Task.checkCancellation()
        guard resolvedRoutesByID[route.id]?.credentials == credentials,
              preferences.balanceConfigs[route.id] == original,
              !background || scheduledConfig(route) == config else { throw BalanceIssue.changed }
        let amounts: [BalanceAmount]
        do { amounts = try config.decode(response, scale: scale) }
        catch BalanceIssue.format where config.provider == .gateway { throw BalanceIssue.unsupported }
        if preferences.balanceConfigs[route.id] != config {
            var updated = preferences
            updated.balanceConfigs[route.id] = config
            do { try persist(updated) } catch { throw BalanceIssue.save }
            preferences = updated
        }
        balances[route.id] = .init(amounts: amounts, checked: .now)
        balanceFailures[route.id] = nil
        if !background { syncBalanceWorkers(reset: route.id) }
        await evaluateBalanceAlert(route, amounts: amounts)
    }
    public var routes: [RouteEntry] = []
    public var removed: [RemovedRoute] = []
    public var manualBannedIDs: Set<String> = []
    public var fetchedRoutes = false
    public var verifyingRoutes = false
    public var isOffline = false
    public var isOpeningRoute = false
    public var routeError: String?
    private var pendingReload: Bool?

    public var claudeUsage: ClaudeUsageSnapshot?
    public var usageReadFinished = false

    public var sessions: [TerminalSessionInfo] = []
    public var sessionsLoading = true
    public var sessionsMessage: String?

    public var availableUpdate: UpdateRelease?
    public var updateStatusMessage: String?
    public var checkingUpdates = false
    public var showUpdateSheet = false
    public var installProgress: String?
    public var installError: String?

    public var claudeExecutablePath: String?
    public var activeSafeguards: SafeguardsPayload?
    // Only the isolated studio model receives a draft.
    var previewTheme: ThemePackage?
    var incomingTheme: ThemePackage?
    // Retain only the unfinished design, never the preview controller or its mock account.
    var studioDraft: StudioDraft?
    var workspaceVisible = false
    var panelEdge = PanelEdge.top
    private(set) var seasonalResource = SeasonalIcon.resource("auto")
    func refreshSeasonalIcon(at date: Date = .now) {
        let resource = SeasonalIcon.resource("auto", date: date)
        if seasonalResource != resource { seasonalResource = resource }
    }
    var activeIcon: String {
        preferences.iconChoice == "auto" ? seasonalResource : preferences.iconChoice
    }

    @ObservationIgnored var entryChanged: (() -> Void)?
    let account = AccountState()
    @ObservationIgnored var openAccount: (() -> Void)?
    @ObservationIgnored var openSettings: (() -> Void)?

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
        preferences.selectedFamily == "auto" ? L("默认", "Default") : ModelCatalog.formatDisplayName(preferences.selectedModel)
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
        try? persist(preferences)
    }

    func setActivity(_ active: Bool) throws {
        guard active != preferences.showActivity else { return }
        var updated = preferences
        updated.showActivity = active
        try persist(updated)
        preferences = updated
    }

    func savePricing(_ pricing: UsagePricing) throws {
        var updated = preferences
        updated.pricing = pricing
        try persist(updated)
        preferences = updated
    }

    func setQuota(mode: QuotaDisplay? = nil, visible: Bool? = nil) throws {
        var updated = preferences
        if let mode { updated.quotaDisplay = mode }
        if let visible { updated.showQuota = visible }
        try persist(updated)
        preferences = updated
    }

    func applyGeneral(autoCheck: Bool, modelPicker: String) throws {
        var updated = preferences
        updated.autoCheckUpdates = autoCheck
        updated.modelPickerStyle = modelPicker
        updated.schemaVersion = DataSchema.currentVersion
        try persist(updated)
        preferences = updated
    }

    func applyEntry(location: EntryLocation, icon: String) throws {
        var updated = preferences
        updated.entryLocation = location
        updated.iconChoice = SeasonalIcon.choices.contains { $0.0 == icon } ? icon : "auto"
        try persist(updated)
        preferences = updated
        entryChanged?()
    }

    @discardableResult
    func saveTheme(_ package: ThemePackage, replacing id: UUID? = nil, apply: Bool) throws -> UUID {
        try package.validate()
        var updated = preferences
        guard !updated.themes.contains(where: {
            $0.id != id && $0.package.name.localizedCaseInsensitiveCompare(package.name) == .orderedSame
        }) else { throw ThemeIssue.duplicate }
        let key = id ?? UUID()
        if let id {
            guard let index = updated.themes.firstIndex(where: { $0.id == id }) else { throw ThemeIssue.notFound }
            if !apply && id == updated.activeThemeID && updated.themes[index].package != package { throw ThemeIssue.active }
            updated.themes[index].package = package
        } else {
            updated.themes.append(SavedTheme(id: key, package: package))
        }
        if apply {
            updated.activeThemeID = key
            updated.panelAppearance = package.base
        }
        try persist(updated)
        preferences = updated
        return key
    }

    func deleteTheme(_ id: UUID) throws {
        guard id != preferences.activeThemeID else { throw ThemeIssue.active }
        var updated = preferences
        guard let index = updated.themes.firstIndex(where: { $0.id == id }) else { throw ThemeIssue.notFound }
        updated.themes.remove(at: index)
        try persist(updated)
        preferences = updated
    }

    func applyAppearance(_ style: PanelAppearance) throws {
        guard preferences.panelAppearance != style || preferences.activeThemeID != nil else { return }
        var updated = preferences
        updated.activeThemeID = nil
        updated.schemaVersion = DataSchema.currentVersion
        updated.panelAppearance = style
        try persist(updated)
        preferences = updated
    }

    private func persist(_ value: AppPreferences) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(value)
        let url = storagePaths.settingsFileURL
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: url, options: .atomic)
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
            pendingReload = force || pendingReload == true
            return
        }
        verifyingRoutes = true
        let bansBeforeReload = manualBannedIDs

        let discovery = routeDiscovery
        let prober = routeProber
        let cache = healthCache
        let (discovered, bans, executable) = await Task.detached(priority: .utility) {
            let document = discovery.routeStore.loadDocument()
            return (discovery.loadRoutes(document: document), Set(document.bans.keys), ClaudeLauncher.findExecutable())
        }.value

        if claudeExecutablePath != executable { claudeExecutablePath = executable }
        if manualBannedIDs == bansBeforeReload && bans != manualBannedIDs { manualBannedIDs = bans }
        let resolved = Dictionary(uniqueKeysWithValues: discovered.map { ($0.id, $0) })
        if resolvedRoutesByID != resolved { resolvedRoutesByID = resolved }

        if discovered.isEmpty {
            routes = []
            removed = []
            isOffline = false
            routeError = nil
            fetchedRoutes = true
            verifyingRoutes = false
        } else {
            let report = await prober.verifyRoutes(discovered, cacheStore: cache, force: force, deep: false)
            if routes != report.routes { routes = report.routes }
            if removed != report.removed { removed = report.removed }
            if isOffline != report.isOffline { isOffline = report.isOffline }
            routeError = nil
            fetchedRoutes = true
            verifyingRoutes = false
        }

        syncBalanceWorkers()
        if let forceNext = pendingReload {
            pendingReload = nil
            await reloadRoutes(force: forceNext)
        }
    }

    public func activeBanMap() -> [String: RouteBanBadge] {
        Dictionary(uniqueKeysWithValues: routes.compactMap { route in
            banInfo(for: route).map { (route.id, $0) }
        })
    }

    public func banInfo(for route: RouteEntry) -> RouteBanBadge? {
        if manualBannedIDs.contains(route.id) {
            return RouteBanBadge(badge: L("已屏蔽", "Blocked"), detail: L("已手动屏蔽（右键可恢复）", "Blocked manually. Right-click to restore."), isManual: true)
        }
        let targetModel = (activeModelOverride ?? route.model).trimmingCharacters(in: .whitespacesAndNewlines)
        let isAuto = activeModelOverride == nil
        if !targetModel.isEmpty {
            if let reason = route.modelErrors[targetModel] {
                let modelText = ModelCatalog.formatDisplayName(targetModel)
                let prefix = isAuto ? L("默认模型 \(modelText) 不可用：", "Default model \(modelText) unavailable: ") : L("不支持 \(modelText)：", "Unsupported model \(modelText): ")
                return RouteBanBadge(badge: conciseBanBadge(for: reason, isAuto: isAuto), detail: prefix + routeMessage(reason), isManual: false)
            }
            if !route.supportedModels.isEmpty && !route.supportedModels.contains(targetModel) {
                let modelText = ModelCatalog.formatDisplayName(targetModel)
                return RouteBanBadge(
                    badge: isAuto ? L("需选模型", "Pick model") : L("不支持", "Unsupported"),
                    detail: isAuto ? L("默认模型 \(modelText) 当前不可用", "Default model \(modelText) is unavailable") : L("不支持 \(modelText)", "Unsupported model \(modelText)"),
                    isManual: false
                )
            }
        }
        let needs1M = preferences.enable1M || targetModel.localizedCaseInsensitiveContains("[1m]")
        if needs1M && !route.supports1M {
            let reason = route.reason1M.isEmpty ? L("暂不支持 1M 上下文", "1M context unavailable") : route.reason1M
            return RouteBanBadge(badge: L("无 1M", "No 1M"), detail: routeMessage(reason), isManual: false)
        }
        return nil
    }

    private func conciseBanBadge(for reason: String, isAuto: Bool) -> String {
        if reason.contains("1M") { return L("无 1M", "No 1M") }
        if reason.contains("繁忙") || reason.localizedCaseInsensitiveContains("busy") { return L("渠道忙", "Busy") }
        if reason.contains("超时") { return L("超时", "Timeout") }
        if reason.contains("不支持") || reason.contains("受限") || reason.contains("模型") {
            return isAuto ? L("需选模型", "Pick model") : L("不支持", "Unsupported")
        }
        if reason.contains("无可用渠道") || reason.contains("503") { return L("无渠道", "No channel") }
        return L("不可用", "Unavailable")
    }

    public func toggleManualBan(for route: RouteEntry) {
        if manualBannedIDs.contains(route.id) {
            manualBannedIDs.remove(route.id)
            try? routeStore.clearBan(routeID: route.id)
        } else {
            manualBannedIDs.insert(route.id)
            try? routeStore.setBan(RouteBan(routeID: route.id, reason: "手动屏蔽"))
        }
        syncBalanceWorkers()
    }

    public func deleteManagedRoute(id: String) async {
        if (try? DesktopProfiles().status().routeID) == id {
            routeError = L("请先在桌面面板切换线路或恢复原配置，再删除此线路。", "Switch routes or restore your previous profile in Desktop before deleting this route.")
            return
        }
        do {
            try routeStore.deleteManagedRoute(id: id)
            if preferences.balanceConfigs[id] != nil { try clearBalance(id) }
        } catch { routeError = L("无法完成线路或余额设置清理。", "Could not finish clearing route or balance settings.") }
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
                return (true, L("已安全写入 Keychain 并加入路线（\(record.name)）", "Saved credentials to Keychain and added \(record.name)."))
            }
            return (true, L("已保存「\(record.name)」，当前状态：\(outcome.health.reason)", "Saved \(record.name). Status: \(routeMessage(outcome.health.reason))"))
        } catch {
            return (false, L("保存失败：无法写入 Keychain 或配置目录", "Save failed. Check Keychain and folder permissions."))
        }
    }

    public func launch(_ route: RouteEntry, continueSession: Bool = false, directory: String? = nil) {
        guard banInfo(for: route) == nil else { return }
        guard let resolved = resolvedRoutesByID[route.id] else {
            routeError = L("路线凭证已失效，请点击刷新重试。", "Route credentials expired. Refresh and retry.")
            return
        }
        guard let executable = ClaudeLauncher.findExecutable() else {
            routeError = L("未找到 claude CLI，请先安装 Claude Code。", "Install Claude Code to use the claude CLI.")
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
                    routeError = L("无法打开 Terminal，请在「系统设置 → 隐私与安全性 → 自动化」中允许控制终端。", "Allow control of Terminal in System Settings → Privacy & Security → Automation.")
                }
            } catch {
                routeError = L("生成临时启动配置失败，请检查缓存目录权限。", "Cannot create launch configuration. Check cache permissions.")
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
        chooser.prompt = L("在此目录启动", "Start here")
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
        guard !Task.isCancelled else { return }
        let scan = Task.detached(priority: .utility) {
            reader.read(now: .now, folder: folder)
        }
        let snapshot = await withTaskCancellationHandler {
            await scan.value
        } onCancel: {
            scan.cancel()
        }
        guard !Task.isCancelled else { return }
        if claudeUsage != snapshot { claudeUsage = snapshot }
        if !usageReadFinished { usageReadFinished = true }
    }

    public func refreshSessions() async {
        let found = await terminalAdapter.discoverSessions()
        guard !Task.isCancelled else { return }
        if sessions != found { sessions = found }
        if sessionsLoading { sessionsLoading = false }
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
            sessionsMessage = L("切换失败，请确认标签页仍打开并已授权控制 Terminal。", "Could not switch. Check the tab and Terminal automation permissions.")
        }
    }

    public func setSessionLabel(_ label: String, for sessionID: String) {
        let trimmed = label.trimmingCharacters(in: .whitespacesAndNewlines)
        preferences.sessionLabels[sessionID] = trimmed.isEmpty ? nil : trimmed
        savePreferences()
    }

    // MARK: - Updates

    func checkForUpdates(manual: Bool = false, using providerOverride: (any UpdateProvider)? = nil) async {
        if !manual && !preferences.autoCheckUpdates { return }
        guard !checkingUpdates, !showUpdateSheet, installProgress == nil else { return }
        checkingUpdates = true
        installError = nil
        let provider = providerOverride ?? GitHubReleaseUpdateProvider(
            config: config.update,
            cacheStore: updateCache,
            skippedVersion: manual ? nil : preferences.skippedVersion
        )
        let outcome = await provider.checkForUpdates(currentVersion: config.shortVersion)
        checkingUpdates = false
        guard !showUpdateSheet, manual || preferences.autoCheckUpdates else { return }
        switch outcome {
        case .notConfigured:
            availableUpdate = nil
            updateStatusMessage = manual ? L("尚未配置更新仓库", "No update repository configured") : nil
        case .upToDate:
            availableUpdate = nil
            updateStatusMessage = manual ? L("当前已是最新版本（v\(config.shortVersion)）", "Up to date (v\(config.shortVersion))") : nil
        case .updateAvailable(let release):
            availableUpdate = release
            updateStatusMessage = L("发现新版本 v\(release.version)", "Version \(release.version) available")
            if manual { showUpdateSheet = true }
        case .failed(let message):
            updateStatusMessage = manual ? message : nil
        }
    }

    func installUpdate(confirmed release: UpdateRelease) async {
        guard showUpdateSheet, availableUpdate == release, installProgress == nil,
              !switchingDesktop, !checkingUpdates else { return }
        installError = nil
        installProgress = L("下载并验证中…", "Downloading and verifying…")
        updateStatusMessage = installProgress
        do {
            let prepared = try await AppUpdater.prepare(version: release.version,
                current: config.shortVersion, target: Bundle.main.bundleURL)
            installProgress = L("正在重启…", "Restarting…")
            updateStatusMessage = installProgress
            try await Task.detached(priority: .userInitiated) { try prepared.install() }.value
            // The replacement has confirmed startup and committed the swap.
            // Only this process may exit here, never a client or another installation.
            showUpdateSheet = false
            UpdateHandoff.finishCurrentProcess()
        } catch {
            installProgress = nil
            installError = error.localizedDescription
            updateStatusMessage = L("更新失败：", "Update failed: ") + error.localizedDescription
        }
    }

    public func skipAvailableUpdate() {
        guard let release = availableUpdate else { return }
        guard installProgress == nil else { return }
        preferences.skippedVersion = release.version
        savePreferences()
        availableUpdate = nil
        showUpdateSheet = false
        updateStatusMessage = L("已跳过 v\(release.version)", "Skipped v\(release.version)")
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
