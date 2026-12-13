import Foundation
import Security
import Testing

@testable import MorseModels

/// A different RSA key for every fake issuer. No credential or signing key leaves the test.
struct TestOpenAIIdentity: Sendable {
    let token: String
    let jwks: String

    init(
        nonce: String, client: String = "issued", subject: String = "person", expires: Double = 4_000_000_000,
        extraAudience: String? = nil, authorizedParty: String? = nil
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
        let attributes =
            [
                kSecAttrKeyType as String: kSecAttrKeyTypeRSA, kSecAttrKeySizeInBits as String: 2048,
            ] as [String: Any] as CFDictionary
        let key = try #require(SecKeyCreateRandomKey(attributes, nil))
        let publicKey = try #require(SecKeyCopyPublicKey(key))
        let der = try #require(SecKeyCopyExternalRepresentation(publicKey, nil) as Data?)
        let signature = try #require(
            SecKeyCreateSignature(key, .rsaSignatureMessagePKCS1v15SHA256, message as CFData, nil) as Data?)
        // A PKCS #1 public key ends with the 256-byte modulus and DER integer 65537.
        let modulus = Data(der.dropLast(5).suffix(256)).base64URL
        jwks =
            #"{"keys":[{"kty":"EC"},{"kty":"RSA","kid":"test","alg":"RS256","use":"sig","n":"\#(modulus)","e":"AQAB"}]}"#
        token = "\(header).\(payload).\(signature.base64URL)"
    }
}
