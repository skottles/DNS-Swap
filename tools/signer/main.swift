//
//  main.swift
//  DNS Swap — Sparkle appcast signing tool
//
//  A minimal EdDSA (Ed25519) signer for DNS Swap's Sparkle appcast. It
//  reproduces the part of Sparkle's official `sign_update` tool that this
//  project needs: sign an update archive with the private Ed25519 seed and
//  print the signature so it can be embedded in appcast.xml as
//  sparkle:edSignature.
//
//  The Ed25519 implementation is Sparkle's vendored ed25519 (see ed25519/),
//  licensed under the zlib license.
//
//  Usage:
//
//    sign-update --ed-key-file <seed-file> <update-file>
//
//      Signs <update-file> and prints a line like:
//        sparkle:edSignature="BASE64..." length="NNNN"
//
//    sign-update --verify --ed-key-file <seed-file> <update-file> <base64-signature>
//
//      Verifies that <base64-signature> is valid for <update-file>.
//
//  <seed-file> must contain the base64-encoded 32-byte Ed25519 seed — the
//  same format Sparkle's `generate_keys` tool stores in the Keychain and the
//  same format this project's private key file uses (see
//  ~/Desktop/Safe Place/DNS Swap Sparkle Private Key/dnsswap-seed.txt).
//

import Foundation

// MARK: - Errors & argument handling

enum ToolError: Error {
    case failure(String)

    var localizedDescription: String {
        switch self {
        case .failure(let text):
            return text
        }
    }
}

func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data("sign-update: \(message)\n".utf8))
    exit(1)
}

struct ToolArguments {
    var edKeyFile: String?
    var verify: Bool
    var files: [String]
}

func parseArguments(_ arguments: Array<String>) -> ToolArguments {
    var edKeyFile: String? = nil
    var verify = false
    var files: [String] = []

    var index = 1
    while index < arguments.count {
        let argument = arguments[index]
        switch argument {
        case "--verify":
            verify = true
            index += 1
        case "--ed-key-file", "-f":
            guard index + 1 < arguments.count else {
                fail("\(argument) requires a path argument")
            }
            edKeyFile = arguments[index + 1]
            index += 2
        default:
            files.append(argument)
            index += 1
        }
    }

    return ToolArguments(edKeyFile: edKeyFile, verify: verify, files: files)
}

// MARK: - Key handling (mirrors Sparkle's Secret.swift flow)

/// Reads a base64 seed from a file and derives the Ed25519 key pair from it.
///
/// This is the "new format" secret Sparkle uses: a 32-byte seed from which
/// the 64-byte private key and 32-byte public key are derived via
/// `ed25519_create_keypair`.
func loadKeys(seedPath: String) throws -> (publicKey: Data, privateKey: Data) {
    let contents = try String(contentsOfFile: seedPath, encoding: .utf8)
    let base64String = contents.trimmingCharacters(in: .whitespacesAndNewlines)

    guard let seed = Data(base64Encoded: base64String) else {
        throw ToolError.failure("could not decode \(seedPath) as a base64 seed")
    }
    guard seed.count == 32 else {
        throw ToolError.failure("expected a 32-byte seed in \(seedPath), got \(seed.count) bytes")
    }

    var publicKey = Array<UInt8>(repeating: 0, count: 32)
    var privateKey = Array<UInt8>(repeating: 0, count: 64)

    seed.withUnsafeBytes { seedBytes in
        publicKey.withUnsafeMutableBytes { publicBytes in
            privateKey.withUnsafeMutableBytes { privateBytes in
                ed25519_create_keypair(
                    publicBytes.baseAddress!.assumingMemoryBound(to: UInt8.self),
                    privateBytes.baseAddress!.assumingMemoryBound(to: UInt8.self),
                    seedBytes.baseAddress!.assumingMemoryBound(to: UInt8.self)
                )
            }
        }
    }

    return (publicKey: Data(publicKey), privateKey: Data(privateKey))
}

// MARK: - Signing & verification

func signData(_ data: Data, publicKey: Data, privateKey: Data) -> Data {
    var signature = Array<UInt8>(repeating: 0, count: 64)

    data.withUnsafeBytes { dataBytes in
        publicKey.withUnsafeBytes { publicBytes in
            privateKey.withUnsafeBytes { privateBytes in
                signature.withUnsafeMutableBytes { signatureBytes in
                    ed25519_sign(
                        signatureBytes.baseAddress!.assumingMemoryBound(to: UInt8.self),
                        dataBytes.baseAddress!.assumingMemoryBound(to: UInt8.self),
                        data.count,
                        publicBytes.baseAddress!.assumingMemoryBound(to: UInt8.self),
                        privateBytes.baseAddress!.assumingMemoryBound(to: UInt8.self)
                    )
                }
            }
        }
    }

    return Data(signature)
}

func verifySignature(_ signature: Data, data: Data, publicKey: Data) -> Bool {
    guard signature.count == 64 else { return false }

    return signature.withUnsafeBytes { signatureBytes in
        data.withUnsafeBytes { dataBytes in
            publicKey.withUnsafeBytes { publicBytes in
                ed25519_verify(
                    signatureBytes.baseAddress!.assumingMemoryBound(to: UInt8.self),
                    dataBytes.baseAddress!.assumingMemoryBound(to: UInt8.self),
                    data.count,
                    publicBytes.baseAddress!.assumingMemoryBound(to: UInt8.self)
                ) != 0
            }
        }
    }
}

// MARK: - Entry point

let arguments = parseArguments(CommandLine.arguments)

guard let seedPath = arguments.edKeyFile else {
    fail("--ed-key-file <path> is required (path to a file containing the base64 Ed25519 seed)")
}

guard !arguments.files.isEmpty else {
    fail("no update file given")
}

let fileURL = URL(fileURLWithPath: arguments.files[0], isDirectory: false).resolvingSymlinksInPath()

let fileData: Data
let keys: (publicKey: Data, privateKey: Data)

do {
    keys = try loadKeys(seedPath: seedPath)
    fileData = try Data(contentsOf: fileURL)
} catch {
    fail(error.localizedDescription)
}

let publicKey = keys.publicKey
let privateKey = keys.privateKey

if arguments.verify {
    guard arguments.files.count >= 2 else {
        fail("verify mode requires the expected base64 signature as a second argument")
    }

    guard let expectedSignature = Data(base64Encoded: arguments.files[1]) else {
        fail("could not decode the expected signature as base64")
    }

    if verifySignature(expectedSignature, data: fileData, publicKey: publicKey) {
        print("OK: signature is valid for \(fileURL.lastPathComponent)")
        exit(0)
    } else {
        fail("signature verification failed for \(fileURL.lastPathComponent)")
    }
} else {
    let signature = signData(fileData, publicKey: publicKey, privateKey: privateKey)
    let base64Signature = signature.base64EncodedString()
    print("sparkle:edSignature=\"\(base64Signature)\" length=\"\(fileData.count)\"")
    exit(0)
}