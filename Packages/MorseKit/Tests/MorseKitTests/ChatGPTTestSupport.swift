import Foundation
import Security
import Synchronization
import Testing

@testable import MorseChatGPT
@testable import MorseModels

/// Generate one in-memory key per fake issuer. Generating one per login
/// competes with the timing-sensitive audio tests in the parallel suite.
struct TestOpenAIIdentity: Sendable {
    private static let issuer = Mutex(makeKey())

    private static func makeKey() -> SecKey? {
        let attributes =
            [
                kSecAttrKeyType as String: kSecAttrKeyTypeRSA, kSecAttrKeySizeInBits as String: 2048,
            ] as [String: Any] as CFDictionary
        return SecKeyCreateRandomKey(attributes, nil)
    }

    let token: String
    let jwks: String

    init(
        nonce: String, client: String = "issued", subject: String = "person", expires: Double = 4_000_000_000,
        extraAudience: String? = nil, authorizedParty: String? = nil, otherIssuer: Bool = false
    ) throws {
        let header = Data(#"{"alg":"RS256","kid":"test"}"#.utf8).base64URL
        var claims: [String: Any] = [
            "iss": "https://auth.openai.com", "sub": subject, "aud": client, "exp": expires,
            "nonce": nonce, "email": "person@example.com",
        ]
        if let extraAudience { claims["aud"] = [client, extraAudience] }
        claims["azp"] = authorizedParty
        let payload = try JSONSerialization.data(withJSONObject: claims).base64URL
        let message = Data("\(header).\(payload)".utf8)
        let (der, signature) = try Self.issuer.withLock { shared in
            let key = try #require(otherIssuer ? Self.makeKey() : shared)
            let publicKey = try #require(SecKeyCopyPublicKey(key))
            let der = try #require(SecKeyCopyExternalRepresentation(publicKey, nil) as Data?)
            let signature = try #require(
                SecKeyCreateSignature(key, .rsaSignatureMessagePKCS1v15SHA256, message as CFData, nil) as Data?)
            return (der, signature)
        }
        // A PKCS #1 public key ends with the 256-byte modulus and DER integer 65537.
        let modulus = Data(der.dropLast(5).suffix(256)).base64URL
        jwks =
            #"{"keys":[{"kty":"EC"},{"kty":"RSA","kid":"test","alg":"RS256","use":"sig","n":"\#(modulus)","e":"AQAB"}]}"#
        token = "\(header).\(payload).\(signature.base64URL)"
    }
}
