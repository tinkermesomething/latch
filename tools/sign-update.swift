// Ed25519 signing for latch update packages.
//
//   swift tools/sign-update.swift keygen
//       Prints a new private key (keep secret!) and the public key (embed in UpdateVerifier.swift).
//   LATCH_SIGNING_KEY=<base64 private key> swift tools/sign-update.swift sign <file>
//       Writes <file>.sig (base64 signature). The app refuses to install a pkg without a valid .sig.
import CryptoKit
import Foundation

func fail(_ msg: String) -> Never {
    FileHandle.standardError.write(Data("error: \(msg)\n".utf8))
    exit(1)
}

let args = CommandLine.arguments
guard args.count >= 2 else { fail("usage: sign-update.swift keygen | sign <file>") }

switch args[1] {
case "keygen":
    let key = Curve25519.Signing.PrivateKey()
    print("PRIVATE (secret, store in 1Password + GitHub secret LATCH_SIGNING_KEY):")
    print(key.rawRepresentation.base64EncodedString())
    print("PUBLIC (embed in Sources/UpdateVerifier.swift):")
    print(key.publicKey.rawRepresentation.base64EncodedString())

case "sign":
    guard args.count == 3 else { fail("usage: sign-update.swift sign <file>") }
    guard let b64 = ProcessInfo.processInfo.environment["LATCH_SIGNING_KEY"], !b64.isEmpty else {
        fail("LATCH_SIGNING_KEY is not set")
    }
    guard let raw = Data(base64Encoded: b64.trimmingCharacters(in: .whitespacesAndNewlines)),
          let key = try? Curve25519.Signing.PrivateKey(rawRepresentation: raw) else {
        fail("LATCH_SIGNING_KEY is not a valid base64 ed25519 private key")
    }
    guard let data = FileManager.default.contents(atPath: args[2]) else { fail("cannot read \(args[2])") }
    guard let sig = try? key.signature(for: data) else { fail("signing failed") }
    do { try Data(sig.base64EncodedData() + Data("\n".utf8)).write(to: URL(fileURLWithPath: args[2] + ".sig")) }
    catch { fail("cannot write signature: \(error.localizedDescription)") }
    print("signed \(args[2]) -> \(args[2]).sig")

default:
    fail("unknown command \(args[1])")
}
