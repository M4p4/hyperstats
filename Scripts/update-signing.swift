// Maintainer tool for the key that signs HyperStats updates (Ed25519).
//
// The app only installs an update whose archive carries a valid signature from this key;
// the matching public key is compiled into the app (Updater.swift).
//
//   update-signing generate       create the key, keep it in the login Keychain, write the
//                                 private key to stdout (pipe it straight into a secret
//                                 store) and the public key to stderr
//   update-signing private        write the private key from the Keychain to stdout
//   update-signing public         print the public key
//   update-signing sign <file>    print the signature of <file>, using the private key in
//                                 $UPDATE_SIGNING_KEY (or the Keychain); the public key
//                                 goes to stderr
import CryptoKit
import Foundation
import Security

let service = "com.m4p4.hyperstats.update-signing-key"
let account = "ed25519"

func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data("error: \(message)\n".utf8))
    exit(1)
}

func note(_ message: String) {
    FileHandle.standardError.write(Data("\(message)\n".utf8))
}

func keychainQuery() -> [CFString: Any] {
    [kSecClass: kSecClassGenericPassword, kSecAttrService: service, kSecAttrAccount: account]
}

func keyFromKeychain() -> Curve25519.Signing.PrivateKey? {
    var query = keychainQuery()
    query[kSecReturnData] = true
    var item: CFTypeRef?
    guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess, let data = item as? Data else { return nil }
    return try? Curve25519.Signing.PrivateKey(rawRepresentation: data)
}

func keyFromEnvironment() -> Curve25519.Signing.PrivateKey? {
    guard let text = ProcessInfo.processInfo.environment["UPDATE_SIGNING_KEY"]?.trimmingCharacters(in: .whitespacesAndNewlines),
          !text.isEmpty else { return nil }
    guard let data = Data(base64Encoded: text), let key = try? Curve25519.Signing.PrivateKey(rawRepresentation: data) else {
        fail("UPDATE_SIGNING_KEY is not a valid key")
    }
    return key
}

func publicText(_ key: Curve25519.Signing.PrivateKey) -> String { key.publicKey.rawRepresentation.base64EncodedString() }

let args = Array(CommandLine.arguments.dropFirst())
switch args.first {
case "generate":
    if keyFromKeychain() != nil { fail("a key already exists in the Keychain; refusing to replace it") }
    let key = Curve25519.Signing.PrivateKey()
    var item = keychainQuery()
    item[kSecValueData] = key.rawRepresentation
    item[kSecAttrLabel] = "HyperStats update signing key"
    item[kSecAttrComment] = "Signs HyperStats releases. Losing it means users must install one release by hand."
    let status = SecItemAdd(item as CFDictionary, nil)
    guard status == errSecSuccess else { fail("could not save the key to the Keychain (status \(status))") }
    note("public key: \(publicText(key))")
    print(key.rawRepresentation.base64EncodedString())

case "private":
    guard let key = keyFromKeychain() else { fail("no key in the Keychain") }
    print(key.rawRepresentation.base64EncodedString())

case "public":
    guard let key = keyFromEnvironment() ?? keyFromKeychain() else { fail("no key in $UPDATE_SIGNING_KEY or the Keychain") }
    print(publicText(key))

case "sign":
    guard args.count == 2 else { fail("usage: update-signing sign <file>") }
    guard let key = keyFromEnvironment() ?? keyFromKeychain() else { fail("no key in $UPDATE_SIGNING_KEY or the Keychain") }
    guard let data = FileManager.default.contents(atPath: args[1]) else { fail("cannot read \(args[1])") }
    guard let signature = try? key.signature(for: data) else { fail("signing failed") }
    note("public key: \(publicText(key))")
    print(signature.base64EncodedString())

default:
    fail("usage: update-signing generate | private | public | sign <file>")
}
