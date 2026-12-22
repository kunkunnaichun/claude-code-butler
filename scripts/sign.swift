import CryptoKit
import Foundation

let args = CommandLine.arguments
guard args.count == 3 || args.count == 4 else { exit(64) }
let file = URL(fileURLWithPath: args[2])
typealias Key = Curve25519.Signing.PrivateKey
switch args[1] {
case "init":
    try Key().rawRepresentation.write(to: file, options: .withoutOverwriting)
case "public":
    print(try Key(rawRepresentation: Data(contentsOf: file)).publicKey.rawRepresentation.base64EncodedString())
case "sign" where args.count == 4:
    let archive = URL(fileURLWithPath: args[3])
    let key = try Key(rawRepresentation: Data(contentsOf: file))
    try key.signature(for: Data(contentsOf: archive)).write(to: archive.appendingPathExtension("sig"))
default: exit(64)
}
