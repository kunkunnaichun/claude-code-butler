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
        #expect(snapshot?.today.calls == 1)
        #expect(snapshot?.today.tokens == 240)
        #expect(snapshot?.month.calls == 2)
        #expect(snapshot?.month.tokens == 540)
        #expect(snapshot?.models["claude-sonnet-5"]?.tokens == 240)
        #expect(snapshot?.models["claude-opus-5-5"]?.tokens == 300)
        #expect(snapshot?.models["<synthetic>"] == nil)
    }

    @Test("Missing projects folder returns nil cleanly")
    func missingFolderReturnsNil() {
        let missing = FileManager.default.temporaryDirectory
            .appendingPathComponent("butler-missing-\(UUID().uuidString)", isDirectory: true)
        let reader = ClaudeUsageReader()
        #expect(reader.read(folder: missing) == nil)
    }
}
