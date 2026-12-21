import Foundation
import MorseShell
import Testing

@testable import MorseModels

@Suite struct VisualAdapterTests {
    @Test(arguments: ["openai", "anthropic", "router"])
    func selectedModel(_ adapter: String) async throws {
        let name = adapter == "router" ? "vision" : "custom-illustrator"
        let source = "function build(T,s,c,R,K){K.lathe(s,K.metal(123),[[1,0],[1,1]]);return(t,u)=>s.rotation.x=t+u}"
        let header = #"// {"title":"Lathe","summary":"Rotates","control":"Tilt"}"#
        let http = ProviderTestHTTP { request in
            if request.httpMethod == "GET" { return RouterFixture.catalog(request) }
            let body = try #require(request.httpBody)
            let json = try #require(JSONSerialization.jsonObject(with: body) as? [String: Any])
            #expect(json["model"] as? String == name)
            #expect(String(decoding: body, as: UTF8.self).contains("K.lathe"))
            var stream = ""
            for piece in [header, "\n", source] {
                let token = String(decoding: try JSONEncoder().encode(piece), as: UTF8.self)
                switch adapter {
                case "openai": stream += #"data: {"type":"response.output_text.delta","delta":\#(token)}"# + "\n"
                case "anthropic":
                    stream +=
                        #"data: {"type":"content_block_delta","index":0,"delta":{"type":"text_delta","text":\#(token)}}"#
                        + "\n"
                default: stream += #"data: {"choices":[{"delta":{"content":\#(token)}}]}"# + "\n"
                }
            }
            switch adapter {
            case "openai": stream += #"data: {"type":"response.completed"}"#
            case "anthropic": stream += #"data: {"type":"message_stop"}"#
            default: stream += #"data: {"choices":[{"delta":{},"finish_reason":"stop"}]}"# + "\ndata: [DONE]"
            }
            return (200, stream)
        }
        let planner: any Planner
        switch adapter {
        case "openai": planner = Planners.openAI(model: name, key: "fixture", http: http)
        case "anthropic": planner = AnthropicPlanner(model: name, key: "fixture", http: http)
        default:
            planner = OpenRouterPlanner(
                model: name, key: "fixture", http: http, catalog: OpenRouterCatalog(http: http), effort: nil)
        }
        let result = try await SpatialProgram.generate("Draw a 3D vase", prior: nil, planner: planner, efficient: true)
        #expect(result.source == source)
        #expect(result.title == "Lathe")
    }

    @Test func preserveFullEditAndRepairInstructions() async throws {
        let source = "function build(T,s,c){return(t,u)=>s.rotation.y=t+u}"
        let reply = #"// {"title":"Tilt","summary":"Rotates","control":"Tilt"}"# + "\n" + source
        for prior in [nil, reply] {
            let planner = ScriptedPlanner(pieces: [reply])
            _ = try await SpatialProgram.generate(
                "Draw a 3D vase", prior: prior, planner: planner, repair: prior == nil, efficient: true)
            let turn = try #require(planner.asked.withLock { $0.first })
            #expect(!turn.instructions.contains("K.lathe"))
            #expect(turn.instructions.contains("userData.part"))
        }
    }
}
