import Foundation
import MorseModelCore
import Security

/// Verify the OpenID token before using even the email for a label. The token cannot
/// choose a signing algorithm, key server or issuer. OpenAI currently publishes RS256.
struct ChatGPTIdentity: Decodable, Sendable {
    let sub: String
    let email: String?
    private let iss: String
    private let exp: TimeInterval
    private let aud: Audience
    private let azp: String?
    private let nonce: String?

    private struct Audience: Decodable {
        let values: [String]

        init(from decoder: any Decoder) throws {
            let value = try decoder.singleValueContainer()
            if let single = try? value.decode(String.self) {
                values = [single]
            } else {
                values = try value.decode([String].self)
            }
        }
    }

    private struct Header: Decodable {
        let alg: String
        let kid: String
    }

    private struct KeySet: Decodable {
        let keys: [SigningKey]
    }

    static func verify(_ token: String, clientID: String, nonce: String, http: any HTTP) async throws -> Self {
        let parts = token.split(separator: ".", omittingEmptySubsequences: false).map(String.init)
        let decoder = JSONDecoder()
        guard parts.count == 3,
            let headerData = Data(base64URL: parts[0]), let header = try? decoder.decode(Header.self, from: headerData),
            header.alg == "RS256", !header.kid.isEmpty, let signature = Data(base64URL: parts[2]),
            let payload = Data(base64URL: parts[1]), let claims = try? decoder.decode(Self.self, from: payload),
            claims.iss == ChatGPTAuthorization.issuer, claims.aud.values.contains(clientID),
            claims.azp == clientID || (claims.azp == nil && claims.aud.values.count == 1),
            claims.nonce == nonce, !claims.sub.isEmpty, claims.exp > Date.now.timeIntervalSince1970
        else { throw ChatGPTError.invalidIdentity }

        let url = URL(string: "\(ChatGPTAuthorization.issuer)/.well-known/jwks.json")!
        let (data, response) = try await http.send(URLRequest(url: url, timeoutInterval: 12))
        guard response.statusCode == 200 else { throw ChatGPTError.unavailable }
        let message = Data("\(parts[0]).\(parts[1])".utf8)
        guard let keys = try? decoder.decode(KeySet.self, from: data).keys,
            let key = keys.first(where: { $0.kid == header.kid }),
            key.verify(signature: signature, message: message)
        else { throw ChatGPTError.invalidIdentity }
        return claims
    }
}

private struct SigningKey: Decodable {
    let kid: String?
    let kty: String
    let use: String?
    let alg: String?
    let n: String?
    let e: String?

    func verify(signature: Data, message: Data) -> Bool {
        guard kty == "RSA", use == nil || use == "sig", alg == nil || alg == "RS256",
            let n, let modulus = Data(base64URL: n), (256...1024).contains(modulus.count),
            let e, let exponent = Data(base64URL: e), (1...8).contains(exponent.count)
        else { return false }
        let der = Self.der(0x30, Self.integer(modulus) + Self.integer(exponent))
        let attributes =
            [
                kSecAttrKeyType as String: kSecAttrKeyTypeRSA,
                kSecAttrKeyClass as String: kSecAttrKeyClassPublic,
            ] as CFDictionary
        guard let key = SecKeyCreateWithData(der as CFData, attributes, nil) else { return false }
        return SecKeyVerifySignature(
            key, .rsaSignatureMessagePKCS1v15SHA256, message as CFData, signature as CFData, nil)
    }

    // Security accepts a PKCS #1 public key, a DER sequence of two positive integers.
    private static func integer(_ magnitude: Data) -> Data {
        der(0x02, magnitude[0] >= 128 ? Data([0]) + magnitude : magnitude)
    }

    private static func der(_ tag: UInt8, _ value: Data) -> Data {
        let count = value.count
        let length: [UInt8]
        if count < 128 {
            length = [UInt8(count)]
        } else if count < 256 {
            length = [0x81, UInt8(count)]
        } else {
            length = [0x82, UInt8(count >> 8), UInt8(count & 255)]
        }
        return Data([tag] + length) + value
    }
}
