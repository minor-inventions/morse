import Foundation
import MorseModelCore

extension ChatGPTAccounts {
    /// The plan's model list is scoped to the signed-in workspace on both platforms.
    public func models(for id: UUID) async throws -> [PlanCatalog.Entry] {
        try await withAccess(to: id) { [http = oauth.http] token in
            var request = URLRequest(url: URL(string: ChatGPTAuthorization.resource + "/models")!, timeoutInterval: 12)
            request.setValue("Bearer " + token, forHTTPHeaderField: "Authorization")
            let (data, response) = try await http.send(request)
            try Task.checkCancellation()
            guard response.statusCode == 200 else {
                try ChatGPTError.reject(status: response.statusCode, body: data)
            }
            let decoder = JSONDecoder()
            decoder.keyDecodingStrategy = .convertFromSnakeCase
            do {
                return try decoder.decode(PlanCatalog.self, from: data).visible
            } catch is DecodingError {
                throw AssistantError.cutOff
            }
        }
    }

    /// One complete answer. The caller owns the prompt and decides how to interpret it.
    public func reply(
        for id: UUID, timeout: TimeInterval, body: @escaping @Sendable () -> [String: Any]
    ) async throws -> String {
        try await withAccess(to: id) { [http = oauth.http] token in
            let request = try URLSession.request(
                URL(string: ChatGPTAuthorization.resource + "/responses")!,
                headers: ["Authorization": "Bearer " + token], body: body(), timeout: timeout)
            var output = ""
            try await http.planResponse(request, separateParts: true) { output += $0 }
            return output
        }
    }
}
