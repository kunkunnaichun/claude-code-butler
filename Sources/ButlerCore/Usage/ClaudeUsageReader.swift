import Foundation

public struct ClaudeUsageSnapshot: Sendable, Equatable {
    // Keep the recorded subset separate so mixed days can use log costs without double billing.
    public struct Recorded: Sendable, Equatable {
        public var usd = 0.0
        public var withoutTokens = 0
        public var calls = 0
        public var input = 0
        public var output = 0
        public var read = 0
        public var write = 0
        public var hour = 0
    }

    public struct Totals: Sendable, Equatable {
        public var calls: Int
        public var input: Int
        public var output: Int
        public var cacheRead: Int
        public var cacheWrite: Int

        public var hourWrite = 0
        public var recorded = Recorded()

        public var tokens: Int { input + output + cacheRead + cacheWrite }

        public init(calls: Int = 0, input: Int = 0, output: Int = 0, cacheRead: Int = 0, cacheWrite: Int = 0) {
            self.calls = calls
            self.input = input
            self.output = output
            self.cacheRead = cacheRead
            self.cacheWrite = cacheWrite
        }

        public mutating func add(_ sample: Sample) {
            calls += 1
            input += sample.input
            output += sample.output
            cacheRead += sample.cacheRead
            cacheWrite += sample.cacheWrite
            hourWrite += sample.hourWrite
            if let usd = sample.costUSD {
                if sample.input + sample.output + sample.cacheRead + sample.cacheWrite == 0 { recorded.withoutTokens += 1 }
                recorded.usd += usd
                recorded.calls += 1
                recorded.input += sample.input
                recorded.output += sample.output
                recorded.read += sample.cacheRead
                recorded.write += sample.cacheWrite
                recorded.hour += sample.hourWrite
            }
        }
    }

    public struct Day: Identifiable, Sendable, Equatable {
        public let date: Date
        public let totals: Totals
        public let models: [String: Totals]
        public var id: Date { date }

        public init(date: Date, totals: Totals, models: [String: Totals] = [:]) {
            self.date = date
            self.totals = totals
            self.models = models
        }
    }

    public struct Sample: Sendable, Equatable {
        public let date: Date
        public let model: String
        public var input: Int
        public var output: Int
        public var cacheRead: Int
        public var cacheWrite: Int

        public var hourWrite = 0
        public var costUSD: Double?

        public init(date: Date, model: String, input: Int, output: Int, cacheRead: Int, cacheWrite: Int) {
            self.date = date
            self.model = model
            self.input = input
            self.output = output
            self.cacheRead = cacheRead
            self.cacheWrite = cacheWrite
        }

        public mutating func merge(_ next: Sample) {
            // Cumulative streaming snapshots may be repeated in several files.
            if let usd = next.costUSD { costUSD = max(costUSD ?? 0, usd) }
            hourWrite = max(hourWrite, next.hourWrite)
            input = max(input, next.input)
            output = max(output, next.output)
            cacheRead = max(cacheRead, next.cacheRead)
            cacheWrite = max(cacheWrite, next.cacheWrite)
        }
    }

    public let month: Totals
    public let today: Totals
    public let days: [Day]
    public let activity: [Day]
    public let models: [String: Totals]

    public init(month: Totals, today: Totals, days: [Day], models: [String: Totals], activity: [Day] = []) {
        self.month = month
        self.today = today
        self.days = days
        self.activity = activity
        self.models = models
    }
}

/// Thread-safe file parse cache keyed by standardized path, invalidated when mtime or size changes.
public final class JSONLFileCache<Value: Sendable>: @unchecked Sendable {
    private let lock = NSLock()
    private var storage: [String: Value] = [:]

    public init() {}

    public func get(_ key: String) -> Value? {
        lock.withLock { storage[key] }
    }

    public func set(_ value: Value, for key: String) {
        lock.withLock { storage[key] = value }
    }

    fileprivate func prune(_ keys: Set<String>) {
        lock.withLock { for key in keys { storage.removeValue(forKey: key) } }
    }

    public func clear() {
        lock.withLock { storage.removeAll() }
    }
}

/// Reads `~/.claude/projects/**/*.jsonl` into 30-day Claude Code usage statistics.
public struct ClaudeUsageReader: Sendable {
    public struct CachedFile: Sendable {
        fileprivate let revision = UUID()
        public let mtime: Date
        public let size: Int
        public let samples: [String: ClaudeUsageSnapshot.Sample]
    }

    private struct Event: Decodable {
        let type: String
        let timestamp: String?
        let requestId: String?
        let uuid: String?
        let isApiErrorMessage: Bool?
        let message: Message?
        let costUSD: LoggedCost?
    }

    private struct LoggedCost: Decodable {
        let amount: Double?
        init(from decoder: Decoder) throws {
            let value = try decoder.singleValueContainer()
            let number = (try? value.decode(Double.self)) ?? (try? value.decode(String.self)).flatMap(Double.init)
            amount = number.flatMap { $0.isFinite && $0 >= 0 ? $0 : nil }
        }
    }

    private struct Message: Decodable {
        let id: String?
        let model: String?
        let usage: Tokens?
    }

    private struct Tokens: Decodable {
        let input_tokens: Int?
        let output_tokens: Int?
        let cache_read_input_tokens: Int?
        let cache_creation_input_tokens: Int?
        let cache_creation: CacheSplit?
    }

    private struct CacheSplit: Decodable {
        let ephemeral_5m_input_tokens: Int?
        let ephemeral_1h_input_tokens: Int?
    }

    // One aggregate per reader. Reuse only when every parsed file and the time window match.
    private struct Aggregate: Sendable {
        let root: String
        let revisions: [String: UUID]
        let zone: TimeZone
        let today: Date
        let asOf: Date
        let nextSample: Date?
        let snapshot: ClaudeUsageSnapshot
    }

    private let aggregate = JSONLFileCache<Aggregate>()
    private let cache: JSONLFileCache<CachedFile>

    public init(cache: JSONLFileCache<CachedFile> = JSONLFileCache()) {
        self.cache = cache
    }

    public func read(
        now: Date = .now,
        folder: URL = StoragePaths().claudeProjectsDirectory,
        calendar baseCalendar: Calendar = .current
    ) -> ClaudeUsageSnapshot? {
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: folder.path, isDirectory: &isDirectory),
              isDirectory.boolValue,
              let enumerator = FileManager.default.enumerator(
            at: folder,
            includingPropertiesForKeys: [.contentModificationDateKey, .fileSizeKey, .isRegularFileKey],
            options: [.skipsHiddenFiles, .skipsPackageDescendants]
        ) else {
            return nil
        }

        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = baseCalendar.timeZone
        let today = calendar.startOfDay(for: now)
        // Monday of the current week plus seven previous calendar weeks.
        let offset = 49 + (calendar.component(.weekday, from: today) + 5) % 7
        guard let activityStart = calendar.date(byAdding: .day, value: -offset, to: today),
              let first = calendar.date(byAdding: .day, value: -29, to: today) else {
            return nil
        }

        var iso: ISO8601DateFormatter?
        var wholeSeconds: ISO8601DateFormatter?
        var decoder: JSONDecoder?
        let usageMarker = Data("\"usage\"".utf8)
        let costMarker = Data("\"costUSD\"".utf8)
        let assistantMarker = Data("\"assistant\"".utf8)
        let root = folder.standardizedFileURL.path
        let previous = aggregate.get("latest")
        var revisions: [String: UUID] = [:]
        var files: [CachedFile] = []

        for case let file as URL in enumerator {
            guard !Task.isCancelled else { return nil }
            guard file.pathExtension == "jsonl",
                  let attributes = try? file.resourceValues(forKeys: [.contentModificationDateKey, .fileSizeKey, .isRegularFileKey]),
                  attributes.isRegularFile == true,
                  let modified = attributes.contentModificationDate,
                  modified >= activityStart else {
                continue
            }

            let size = attributes.fileSize ?? 0
            let cacheKey = file.standardizedFileURL.path
            let current: CachedFile

            if let cached = cache.get(cacheKey), cached.mtime == modified, cached.size == size {
                current = cached
            } else {
                guard let data = try? Data(contentsOf: file, options: .mappedIfSafe) else { continue }
                if iso == nil {
                    let fractional = ISO8601DateFormatter()
                    fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
                    iso = fractional
                    wholeSeconds = ISO8601DateFormatter()
                    decoder = JSONDecoder()
                }
                guard let iso, let wholeSeconds, let decoder else { continue }

                var parsed: [String: ClaudeUsageSnapshot.Sample] = [:]
                JSONLReader.forEachLine(in: data) { line in
                    guard line.count > 20,
                          line.range(of: usageMarker) != nil || line.range(of: costMarker) != nil,
                          line.range(of: assistantMarker) != nil,
                          let event = try? decoder.decode(Event.self, from: line),
                          event.type == "assistant",
                          event.isApiErrorMessage != true,
                          let message = event.message,
                          let model = message.model,
                          !model.isEmpty,
                          model != "<synthetic>",
                          message.usage != nil || event.costUSD?.amount != nil,
                          let timestamp = event.timestamp,
                          let date = iso.date(from: timestamp) ?? wholeSeconds.date(from: timestamp),
                          let key = message.id ?? event.requestId ?? event.uuid else {
                        return
                    }
                    let usage = message.usage
                    let hour = max(0, usage?.cache_creation?.ephemeral_1h_input_tokens ?? 0)
                    let short = max(0, usage?.cache_creation?.ephemeral_5m_input_tokens ?? 0)
                    var sample = ClaudeUsageSnapshot.Sample(
                        date: date,
                        model: model,
                        input: max(0, usage?.input_tokens ?? 0),
                        output: max(0, usage?.output_tokens ?? 0),
                        cacheRead: max(0, usage?.cache_read_input_tokens ?? 0),
                        cacheWrite: max(0, usage?.cache_creation_input_tokens ?? (short + hour))
                    )
                    sample.hourWrite = min(hour, sample.cacheWrite)
                    sample.costUSD = event.costUSD?.amount
                    if var recorded = parsed[key] {
                        recorded.merge(sample)
                        parsed[key] = recorded
                    } else {
                        parsed[key] = sample
                    }
                }
                guard !Task.isCancelled else { return nil }
                current = CachedFile(mtime: modified, size: size, samples: parsed)
                cache.set(current, for: cacheKey)
            }

            revisions[cacheKey] = current.revision
            files.append(current)
        }

        guard !Task.isCancelled else { return nil }
        if let previous, previous.root == root {
            if previous.today == today, previous.zone == calendar.timeZone,
               now >= previous.asOf, previous.nextSample.map({ now < $0 }) ?? true,
               revisions == previous.revisions {
                return previous.snapshot
            }
            cache.prune(Set(previous.revisions.keys).subtracting(revisions.keys))
        }

        var samples: [String: ClaudeUsageSnapshot.Sample] = [:]
        var nextSample: Date?
        for file in files {
            guard !Task.isCancelled else { return nil }
            for (key, sample) in file.samples where sample.date >= activityStart {
                if sample.date > now {
                    nextSample = min(nextSample ?? sample.date, sample.date)
                    continue
                }
                if var recorded = samples[key] {
                    recorded.merge(sample)
                    samples[key] = recorded
                } else {
                    samples[key] = sample
                }
            }
        }

        var month = ClaudeUsageSnapshot.Totals()
        var byDay: [Date: ClaudeUsageSnapshot.Totals] = [:]
        var dailyModels: [Date: [String: ClaudeUsageSnapshot.Totals]] = [:]
        var byModel: [String: ClaudeUsageSnapshot.Totals] = [:]
        for sample in samples.values where sample.input + sample.output + sample.cacheRead + sample.cacheWrite > 0 || sample.costUSD != nil {
            guard !Task.isCancelled else { return nil }
            let day = calendar.startOfDay(for: sample.date)
            byDay[day, default: .init()].add(sample)
            guard day >= first else { continue }
            month.add(sample)
            dailyModels[day, default: [:]][sample.model, default: .init()].add(sample)
            byModel[sample.model, default: ClaudeUsageSnapshot.Totals()].add(sample)
        }

        let days = (0..<30).compactMap { offset -> ClaudeUsageSnapshot.Day? in
            guard let date = calendar.date(byAdding: .day, value: offset, to: first) else { return nil }
            return ClaudeUsageSnapshot.Day(date: date, totals: byDay[date] ?? ClaudeUsageSnapshot.Totals(), models: dailyModels[date] ?? [:])
        }
        let activity = (0...offset).compactMap { index -> ClaudeUsageSnapshot.Day? in
            guard let date = calendar.date(byAdding: .day, value: index, to: activityStart) else { return nil }
            return .init(date: date, totals: byDay[date] ?? .init())
        }
        guard !Task.isCancelled else { return nil }
        let result = ClaudeUsageSnapshot(month: month, today: byDay[today] ?? .init(), days: days, models: byModel, activity: activity)
        aggregate.set(Aggregate(root: root, revisions: revisions, zone: calendar.timeZone, today: today,
                                asOf: now, nextSample: nextSample, snapshot: result), for: "latest")
        return result
    }
}

public enum JSONLReader {
    /// Streams newline-delimited slices without allocating a `Data` copy per line.
    public static func forEachLine(in data: Data, _ body: (Data) -> Void) {
        data.withUnsafeBytes { raw in
            guard let base = raw.baseAddress else { return }
            var offset = 0
            let total = raw.count
            while offset < total && !Task.isCancelled {
                let remaining = total - offset
                let start = base.advanced(by: offset)
                let newlinePtr = memchr(start, 0x0A, remaining)
                let length = newlinePtr.map { UnsafeRawPointer($0) - start } ?? remaining
                if length > 0 {
                    let lineData = Data(
                        bytesNoCopy: UnsafeMutableRawPointer(mutating: start),
                        count: length,
                        deallocator: .none
                    )
                    body(lineData)
                }
                offset += length + (newlinePtr == nil ? 0 : 1)
            }
        }
    }
}
