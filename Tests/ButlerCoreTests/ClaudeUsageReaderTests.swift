import Foundation
import Testing
@testable import ButlerCore

@Suite("M2 Claude Usage Reader")
struct ClaudeUsageReaderTests {
    @Test("Deduplicates streamed message IDs, ignores synthetic/errors, and buckets 30 days")
    func readsAndDeduplicatesJSONL() throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("butler-usage-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let projectDir = root.appendingPathComponent("sample-project", isDirectory: true)
        try FileManager.default.createDirectory(at: projectDir, withIntermediateDirectories: true)

        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        let now = ISO8601DateFormatter().date(from: "2026-12-23T10:00:00Z")!

        let jsonl = [
            // Stream chunk 1 & 2 for same message id -> should keep max per field and count 1 call
            #"{"type":"assistant","timestamp":"2026-12-23T08:00:00.000Z","message":{"id":"msg_1","model":"claude-sonnet-5","usage":{"input_tokens":100,"output_tokens":20,"cache_read_input_tokens":50,"cache_creation_input_tokens":0}}}"#,
            #"{"type":"assistant","timestamp":"2026-12-23T08:00:01.000Z","message":{"id":"msg_1","model":"claude-sonnet-5","usage":{"input_tokens":100,"output_tokens":80,"cache_read_input_tokens":50,"cache_creation_input_tokens":10}}}"#,
            #"{"type":"assistant","timestamp":"2026-11-10T12:00:00Z","message":{"id":"old","model":"older","usage":{"input_tokens":7}}}"#,
            // Earlier day in the 30-day window
            #"{"type":"assistant","timestamp":"2026-12-20T12:00:00Z","message":{"id":"msg_2","model":"claude-opus-5-5","usage":{"input_tokens":200,"output_tokens":100,"cache_read_input_tokens":0,"cache_creation_input_tokens":0}}}"#,
            // Should be ignored (<synthetic> and API error)
            #"{"type":"assistant","timestamp":"2026-12-23T09:00:00Z","message":{"id":"msg_syn","model":"<synthetic>","usage":{"input_tokens":999,"output_tokens":999}}}"#,
            #"{"type":"assistant","isApiErrorMessage":true,"timestamp":"2026-12-23T09:05:00Z","message":{"id":"msg_err","model":"claude-sonnet-5","usage":{"input_tokens":999,"output_tokens":999}}}"#
        ].joined(separator: "\n")

        let fileURL = projectDir.appendingPathComponent("session.jsonl")
        try jsonl.write(to: fileURL, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.modificationDate: now], ofItemAtPath: fileURL.path)

        let reader = ClaudeUsageReader()
        let snapshot = reader.read(now: now, folder: root, calendar: calendar)
        #expect(snapshot != nil)
        #expect(snapshot?.days.count == 30)
        let history = try #require(snapshot?.activity)
        #expect(history.count == 52)
        #expect(calendar.component(.weekday, from: history[0].date) == 2)
        #expect(history.last?.totals == snapshot?.today)
        #expect(history.reduce(0) { $0 + $1.totals.calls } == 3)
        #expect(snapshot?.models["older"] == nil)
        #expect(snapshot?.today.calls == 1)
        #expect(snapshot?.today.tokens == 240)
        #expect(snapshot?.days.last?.models["claude-sonnet-5"] == snapshot?.today)
        #expect(snapshot?.month.calls == 2)
        #expect(snapshot?.month.tokens == 540)
        #expect(snapshot?.models["claude-sonnet-5"]?.tokens == 240)
        #expect(snapshot?.models["claude-opus-5-5"]?.tokens == 300)
        #expect(snapshot?.models["<synthetic>"] == nil)
    }

    @Test func aggregateTracksFilesAndClock() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: root) }
        let cache = JSONLFileCache<ClaudeUsageReader.CachedFile>()
        let reader = ClaudeUsageReader(cache: cache)
        let now = ISO8601DateFormatter().date(from: "2026-12-23T23:00:00Z")!
        func write(_ id: String, _ tokens: Int) throws {
            let file = root.appendingPathComponent(id + ".jsonl")
            let line = #"{"type":"assistant","timestamp":"2026-12-23T23:00:00Z","message":{"id":"\#(id)","model":"demo","usage":{"input_tokens":\#(tokens)}}}"#
            try line.write(to: file, atomically: true, encoding: .utf8)
            try fm.setAttributes([.modificationDate: now], ofItemAtPath: file.path)
        }
        func tokens(_ delta: Double = 0, zone: Int = 0) -> Int? {
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = TimeZone(secondsFromGMT: zone)!
            return reader.read(now: now.addingTimeInterval(delta), folder: root, calendar: calendar)?.today.tokens
        }
        try write("a", 1)
        #expect(tokens(-1) == 0)
        #expect(tokens() == 1)
        #expect(tokens(-1) == 0)
        #expect(tokens(3600) == 0)
        #expect(tokens(3600, zone: 7200) == 1)
        try write("b", 2)
        #expect(tokens() == 3)
        try write("a", 10)
        #expect(tokens() == 12)
        try fm.removeItem(at: root.appendingPathComponent("b.jsonl"))
        #expect(tokens() == 10)
        try write("a", 11)
        cache.clear()
        #expect(tokens() == 11)
    }

    @Test("Missing projects folder returns nil cleanly")
    func missingFolderReturnsNil() {
        let missing = FileManager.default.temporaryDirectory
            .appendingPathComponent("butler-missing-\(UUID().uuidString)", isDirectory: true)
        let reader = ClaudeUsageReader()
        #expect(reader.read(folder: missing) == nil)
    }
}

extension ClaudeUsageReaderTests {
    @Test(.enabled(if: ProcessInfo.processInfo.environment["BUTLER_USAGE_BENCH"] != nil))
    func repeatedUsageRead() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let now = Date.now
        let stamp = ISO8601DateFormatter().string(from: now)
        for batch in 0..<60 {
            let lines = (0..<200).map { i in
                #"{"type":"assistant","timestamp":"\#(stamp)","message":{"id":"\#(batch)-\#(i)","model":"demo","usage":{"input_tokens":150,"output_tokens":12}}}"#
            }
            try lines.joined(separator: "\n").write(to: root.appendingPathComponent("\(batch).jsonl"), atomically: true, encoding: .utf8)
        }
        let reader = ClaudeUsageReader()
        let first = try #require(reader.read(now: now, folder: root))
        #expect(first.month.calls == 12000)
        var times: [Duration] = []
        for i in 0..<15 {
            let start = ContinuousClock.now
            let result = reader.read(now: now.addingTimeInterval(Double(i) / 100), folder: root)
            times.append(start.duration(to: .now))
            #expect(result == first)
        }
        print("Repeated read median (60 files, 12000 calls):", times.sorted()[7])
    }
}
