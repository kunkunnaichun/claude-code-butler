import Foundation
import Testing
@testable import ButlerCore

struct DesktopProfilesTests {
    let model = "claude-sonnet-5"
    let token = "dummy-test-only"

    private func fixture(_ run: (DesktopProfiles,URL, InMemorySecretStore) throws -> Void) throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let support = root.appendingPathComponent("Library/Application Support")
        try FileManager.default.createDirectory(at: support, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let vault = InMemorySecretStore()
        try run(DesktopProfiles(home: root, secrets: vault, helper: "/Applications/Test.app/Contents/MacOS/Test"),support,vault)
    }

    private func gateway() throws -> DesktopGateway {
        try DesktopGateway(.init(baseURL: "https://gateway.example", authToken: token),
                           models: [model, "custom", model + "[1m]", "claude-opus-5"])
    }

    @Test func validation() throws {
        #expect(try gateway().models == [model,"claude-opus-5"])
        #expect(try gateway().scheme == "bearer")
        let keyed = try DesktopGateway(.init(baseURL:"https://example.com", apiKey:token), models:[model])
        #expect(keyed.scheme == "x-api-key")
        for host in ["http://gateway.example","https://user:pass@gateway.example","https://gateway.example?k=key"] {
            #expect(throws: DesktopIssue.self) {
                try DesktopGateway(.init(baseURL:host, authToken:token), models:[model])
            }
        }
        #expect(throws: DesktopIssue.self) {
            try DesktopGateway(.init(baseURL:"https://gateway.example", apiKey:token), models:["custom","claude-3-5-sonnet"])
        }
        #expect(!DesktopHelper.isClaude(getpid()))
    }

    @Test func preservePreviouslySelectedThirdParty() throws {
        try fixture { store, root, vault in
            let normal = root.appendingPathComponent("Claude/claude_desktop_config.json")
            let third = root.appendingPathComponent("Claude-3p/claude_desktop_config.json")
            let library = root.appendingPathComponent("Claude-3p/configLibrary")
            let meta = library.appendingPathComponent("_meta.json")
            let other = library.appendingPathComponent("other.json")
            for url in [normal,third,meta] {
                try FileManager.default.createDirectory(at: url.deletingLastPathComponent(),withIntermediateDirectories:true)
            }
            let existing = #"{"deploymentMode":"3p","mcpServers":{"local":{}},"preferences":{"locale":"zh"}}"#
            try existing.write(to: normal,atomically:true,encoding:.utf8)
            try existing.write(to: third,atomically:true,encoding:.utf8)
            try #"{"entries":[{"id":"other","name":"CC Switch"}],"appliedId":"other"}"#.write(to:meta,atomically:true,encoding:.utf8)
            try Data("do not touch".utf8).write(to: other)
            #expect(try store.status().title == "CC Switch")
            try store.apply(.route(gateway(),id:"r1",name:"Alpha"))
            let first = try JSONDecoder().decode(DesktopProfiles.State.self,from:Data(contentsOf:store.stateURL))
            let file = library.appendingPathComponent(first.id + ".json")
            #expect(try store.activeToken() == token)
            #expect(try store.status().routeID == "r1")
            for path in [meta,file,normal,third,store.stateURL] {
                let text = try String(contentsOf:path,encoding:.utf8)
                #expect(!text.contains(token))
                #expect(!text.contains("inferenceGatewayApiKey"))
                let attrs = try FileManager.default.attributesOfItem(atPath:path.path)
                #expect(attrs[.posixPermissions] as? Int == 0o600)
            }
            try store.apply(.route(gateway(),id:"r2",name:"Beta"))
            let oldAccount = try #require(first.account)
            #expect(try vault.secret(forAccount:oldAccount) == nil)
            #expect(try store.status().routeID == "r2")
            try store.apply(.official)
            #expect(try store.status().title == "官方登录")
            #expect(!FileManager.default.fileExists(atPath:file.path))
            #expect(throws: DesktopIssue.self) { try store.activeToken() }
            try store.apply(.restore)
            #expect(try store.status().title == "CC Switch")
            #expect(try !store.status().canRestore)
            for path in [normal,third] {
                let restored = try JSONSerialization.jsonObject(with:Data(contentsOf:path)) as? NSDictionary
                #expect(restored == (try JSONSerialization.jsonObject(with:Data(existing.utf8)) as? NSDictionary))
            }
            #expect(try String(contentsOf:other,encoding:.utf8) == "do not touch")
        }
    }

    @Test func restoreFreshInstall() throws {
        try fixture { store, root, _ in
            try store.apply(.route(gateway(), id: "r", name: "Sample"))
            try store.apply(.restore)
            for path in ["Claude/claude_desktop_config.json", "Claude-3p/claude_desktop_config.json",
                         "Claude-3p/configLibrary/_meta.json"] {
                #expect(!FileManager.default.fileExists(atPath: root.appendingPathComponent(path).path))
            }
            #expect(!FileManager.default.fileExists(atPath: store.stateURL.path))
        }
    }

    @Test func retainsDesktopPreferences() throws {
        try fixture { store, root, _ in
            try store.apply(.route(gateway(), id: "r", name: "Sample"))
            let state = try JSONDecoder().decode(DesktopProfiles.State.self, from: Data(contentsOf: store.stateURL))
            let file = root.appendingPathComponent("Claude-3p/configLibrary/" + state.id + ".json")
            var doc = try #require(JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [String: Any])
            doc["locale"] = "zh"
            try JSONSerialization.data(withJSONObject: doc).write(to: file)
            #expect(try store.activeToken() == token)
            try store.apply(.route(gateway(), id: "next", name: "Next"))
            try store.apply(.restore)
            #expect(try JSONDecoder().decode([String:String].self, from: Data(contentsOf: file)) == ["locale":"zh"])
        }
    }

    @Test func refusesChangedEndpoint() throws {
        try fixture { store, root, _ in
            try store.apply(.route(gateway(),id:"r",name:"Sample"))
            let state = try JSONDecoder().decode(DesktopProfiles.State.self,from:Data(contentsOf:store.stateURL))
            let file = root.appendingPathComponent("Claude-3p/configLibrary/" + state.id + ".json")
            let text = try String(contentsOf:file,encoding:.utf8)
            try text.replacingOccurrences(of:"gateway.example",with:"modified.example").write(to:file,atomically:true,encoding:.utf8)
            #expect(throws: DesktopIssue.self) { try store.activeToken() }
            #expect(try store.status().needsRepair)
            #expect(throws: DesktopIssue.self) { try store.apply(.official) }
            let modified = try Data(contentsOf: file)
            try store.apply(.restore)
            #expect(try Data(contentsOf: file) == modified)
            #expect(throws: DesktopIssue.self) { try store.activeToken() }
        }
    }

    @Test func refusesMalformedAndSymlinkedConfig() throws {
        try fixture { store, root, _ in
            let normal = root.appendingPathComponent("Claude")
            try FileManager.default.createSymbolicLink(at: normal,withDestinationURL:root)
            #expect(throws: DesktopIssue.self) { try store.apply(.official) }
            try FileManager.default.removeItem(at:normal)
            try FileManager.default.createDirectory(at: normal,withIntermediateDirectories:false)
            let file = normal.appendingPathComponent("claude_desktop_config.json")
            try Data("invalid".utf8).write(to:file)
            #expect(throws: (any Error).self) { try store.apply(.official) }
            #expect(try Data(contentsOf:file) == Data("invalid".utf8))
        }
    }
}
