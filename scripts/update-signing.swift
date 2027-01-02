import Foundation
import CryptoKit

if CommandLine.arguments.contains("--generate") {
    print(Curve25519.Signing.PrivateKey().rawRepresentation.base64EncodedString())
    exit(0)
}
guard let encoded = ProcessInfo.processInfo.environment["UPDATE_SIGNING_KEY"],
      let raw = Data(base64Encoded: encoded),
      let key = try? Curve25519.Signing.PrivateKey(rawRepresentation: raw) else {
    FileHandle.standardError.write(Data("Configure UPDATE_SIGNING_KEY com uma chave Ed25519 em Base64.\n".utf8))
    exit(1)
}
if CommandLine.arguments.contains("--public-key") {
    print(key.publicKey.rawRepresentation.base64EncodedString())
} else if CommandLine.arguments.count == 3, CommandLine.arguments[1] == "--sign" {
    do {
        let file = URL(fileURLWithPath: CommandLine.arguments[2])
        let signature = try key.signature(for: Data(contentsOf: file, options: .mappedIfSafe))
        try signature.write(to: URL(fileURLWithPath: file.path + ".sig"), options: .atomic)
    } catch {
        FileHandle.standardError.write(Data("Falha ao assinar o pacote.\n".utf8))
        exit(1)
    }
} else {
    exit(64)
}
