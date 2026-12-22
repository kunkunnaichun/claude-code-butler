import Foundation
import Testing
@testable import ButlerCore

@Suite("M2 Route Text Parser")
struct RouteTextParserTests {
    @Test("Parses empty input, missing key, and missing URL diagnostics")
    func diagnosticsForIncompleteInput() {
        let empty = RouteTextParser.parseText("   ")
        #expect(empty.drafts.isEmpty)
        #expect(empty.diagnostics.stage == .empty)

        let onlyURL = RouteTextParser.parseText("https://api.example.com/v1/messages")
        #expect(onlyURL.drafts.isEmpty)
        #expect(onlyURL.diagnostics.stage == .missingKey)

        let onlyKey = RouteTextParser.parseText("sk-abcdef1234567890")
        #expect(onlyKey.drafts.isEmpty)
        #expect(onlyKey.diagnostics.stage == .missingURL)
    }

    @Test("Parses fenced loose JSON snippet with comments and trailing comma")
    func parsesLooseJSONSnippet() {
        let input = """
        ```json
        {
          // relay config
          "env": {
            "ANTHROPIC_BASE_URL": "https://api.example.dev/v1/models",
            "ANTHROPIC_AUTH_TOKEN": "sk-jsonkey-1234567890",
            "ANTHROPIC_MODEL": "claude-opus-5",
          },
        }
        ```
        """
        let result = RouteTextParser.parseText(input)
        #expect(result.drafts.count == 1)
        let draft = result.drafts[0]
        #expect(draft.baseURL == "https://api.example.dev")
        #expect(draft.host == "api.example.dev")
        #expect(draft.key == "sk-jsonkey-1234567890")
        #expect(draft.model == "claude-opus-5")
        #expect(draft.keyMasked == "sk-json...7890")
    }

    @Test("Parses glued chat text, bare domain, and parenthetical key notes")
    func parsesChatTextAndNotes() {
        let input = "relay: api.example.ai/keys(主用)sk-mainkey-1234567890 还有 sk-backupkey-0987654321（备用）"
        let result = RouteTextParser.parseText(input)
        #expect(result.drafts.count == 2)
        #expect(result.drafts[0].baseURL == "https://api.example.ai")
        #expect(result.drafts[0].topUpURL == "https://api.example.ai/keys")
        #expect(result.drafts[1].name.contains("备用"))
    }

    @Test("Marks already-existing route IDs and deduplicates pairs")
    func deduplicatesAndMarksExisting() {
        let existingID = RouteID.make(host: "api.example.com", secret: "sk-dupkey-1234567890")
        let input = """
        export ANTHROPIC_BASE_URL=https://api.example.com
        export ANTHROPIC_AUTH_TOKEN=sk-dupkey-1234567890
        Authorization: Bearer sk-dupkey-1234567890
        """
        let result = RouteTextParser.parseText(input, existingIDs: [existingID])
        #expect(result.drafts.count == 1)
        #expect(result.drafts[0].alreadyExists == true)
    }

    @Test("parseAndProbe classifies Claude-ready response via mocked HTTPClient")
    func parseAndProbeWithMockHTTP() async {
        let mock = MockHTTPClient { _ in
            let json = #"{"data":[{"id":"claude-opus-5-5"},{"id":"claude-sonnet-5"}]}"#
            return HTTPResponseData(statusCode: 200, body: Data(json.utf8))
        }
        let prober = RouteProber(httpClient: mock, retryDelaySeconds: 0)
        let res = await RouteTextParser.parseAndProbe(
            "https://api.example.com sk-probekey-1234567890",
            prober: prober
        )
        #expect(res.diagnostics.stage == .ok)
        #expect(res.candidates.count == 1)
        #expect(res.candidates[0].ok == true)
        #expect(res.candidates[0].isClaudeReady == true)
        #expect(res.candidates[0].claudeModels == ["claude-opus-5-5", "claude-sonnet-5"])
    }
}
