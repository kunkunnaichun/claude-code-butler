// Run this from a trusted source checkout before opening a downloaded app.
import CryptoKit
import Foundation

guard CommandLine.arguments.count == 2 else { exit(64) }
let zip = URL(fileURLWithPath: CommandLine.arguments[1])
let pinned = "PdQeeDRcHSVzzD9VfujV9ktdXZ1qCBUAlZ6VcJ8/uJM="
do {
    let key = try Curve25519.Signing.PublicKey(rawRepresentation: Data(base64Encoded: pinned)!)
    let data = try Data(contentsOf: zip)
    let signature = try Data(contentsOf: zip.appendingPathExtension("sig"))
    guard key.isValidSignature(signature, for: data) else {
        print("Invalid Ed25519 signature")
        exit(1)
    }
    print("Ed25519 OK")
} catch {
    print(error.localizedDescription)
    exit(1)
}
