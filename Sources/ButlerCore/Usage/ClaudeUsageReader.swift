import Foundation

public struct ClaudeUsageSnapshot: Sendable, Equatable {
    public struct Totals: Sendable, Equatable {
        public var calls: Int
        public var input: Int
        public var output: Int
        public var cacheRead: Int
        public var cacheWrite: Int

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
        }
    }

    public struct Day: Identifiable, Sendable, Equatable {
        public let date: Date
        public let totals: Totals
        public var id: Date { date }

        public init(date: Date, totals: Totals) {
            self.date = date
            self.totals = totals
        }
    }

    public struct Sample: Sendable, Equatable {
        public let date: Date
        public let model: String
        public var input: Int
        public var output: Int
        public var cacheRead: Int
        public var cacheWrite: Int

        public init(date: Date, model: String, input: Int, output: Int, cacheRead: Int, cacheWrite: Int) {
            self.date = date
            self.model = model
            self.input = input
            self.output = output
            self.cacheRead = cacheRead
            self.cacheWrite = cacheWrite
        }

        public mutating func merge(_ next: Sample) {
            input = max(input, next.input)
            output = max(output, next.output)
            cacheRead = max(cacheRead, next.cacheRead)
            cacheWrite = max(cacheWrite, next.cacheWrite)
        }
    }

    public let month: Totals
    public let today: Totals
    public let days: [Day]
    public let models: [String: Totals]

    public init(month: Totals, today: Totals, days: [Day], models: [String: Totals]) {
        self.month = month
        self.today = today
        self.days = days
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

    public func clear() {
        lock.withLock { storage.removeAll() }
    }
}

/// Reads `~/.claude/projects/**/*.jsonl` into 30-day Claude Code usage statistics.
public struct ClaudeUsageReader: Sendable {
    public struct CachedFile: Sendable {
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
    }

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
        guard let first = calendar.date(byAdding: .day, value: -29, to: today) else {
            return nil
        }

        var iso: ISO8601DateFormatter?
        var wholeSeconds: ISO8601DateFormatter?
        var decoder: JSONDecoder?
        let usageMarker = Data("\"usage\"".utf8)
        let assistantMarker = Data("\"assistant\"".utf8)
        var samples: [String: ClaudeUsageSnapshot.Sample] = [:]

        for case let file as URL in enumerator {
            guard file.pathExtension == "jsonl",
                  let attributes = try? file.resourceValues(forKeys: [.contentModificationDateKey, .fileSizeKey, .isRegularFileKey]),
                  attributes.isRegularFile == true,
                  let modified = attributes.contentModificationDate,
                  modified >= first else {
                continue
            }

            let size = attributes.fileSize ?? 0
            let cacheKey = file.standardizedFileURL.path
            let fileSamples: [String: ClaudeUsageSnapshot.Sample]

            if let cached = cache.get(cacheKey), cached.mtime == modified, cached.size == size {
                fileSamples = cached.samples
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
                          line.range(of: usageMarker) != nil,
                          line.range(of: assistantMarker) != nil,
                          let event = try? decoder.decode(Event.self, from: line),
                          event.type == "assistant",
                          event.isApiErrorMessage != true,
                          let message = event.message,
                          let model = message.model,
                          !model.isEmpty,
                          model != "<synthetic>",
                          let usage = message.usage,
                          let timestamp = event.timestamp,
                          let date = iso.date(from: timestamp) ?? wholeSeconds.date(from: timestamp),
                          let key = message.id ?? event.requestId ?? event.uuid else {
                        return
                    }
                    let sample = ClaudeUsageSnapshot.Sample(
                        date: date,
                        model: model,
                        input: max(0, usage.input_tokens ?? 0),
                        output: max(0, usage.output_tokens ?? 0),
                        cacheRead: max(0, usage.cache_read_input_tokens ?? 0),
                        cacheWrite: max(0, usage.cache_creation_input_tokens ?? 0)
                    )
                    if var recorded = parsed[key] {
                        recorded.merge(sample)
                        parsed[key] = recorded
                    } else {
                        parsed[key] = sample
                    }
                }
                cache.set(CachedFile(mtime: modified, size: size, samples: parsed), for: cacheKey)
                fileSamples = parsed
            }

            for (key, sample) in fileSamples where (first...now).contains(sample.date) {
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
        var byModel: [String: ClaudeUsageSnapshot.Totals] = [:]
        for sample in samples.values where sample.input + sample.output + sample.cacheRead + sample.cacheWrite > 0 {
            month.add(sample)
            byDay[calendar.startOfDay(for: sample.date), default: ClaudeUsageSnapshot.Totals()].add(sample)
            byModel[sample.model, default: ClaudeUsageSnapshot.Totals()].add(sample)
        }

        let days = (0..<30).compactMap { offset -> ClaudeUsageSnapshot.Day? in
            guard let date = calendar.date(byAdding: .day, value: offset, to: first) else { return nil }
            return ClaudeUsageSnapshot.Day(date: date, totals: byDay[date] ?? ClaudeUsageSnapshot.Totals())
        }
        return ClaudeUsageSnapshot(month: month, today: byDay[today] ?? ClaudeUsageSnapshot.Totals(), days: days, models: byModel)
    }
}

public enum JSONLReader {
    /// Streams newline-delimited slices without allocating a `Data` copy per line.
    public static func forEachLine(in data: Data, _ body: (Data) -> Void) {
        data.withUnsafeBytes { raw in
            guard let base = raw.baseAddress else { return }
            var offset = 0
            let total = raw.count
            while offset < total {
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
