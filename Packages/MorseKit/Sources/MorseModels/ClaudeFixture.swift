#if DEBUG
    import Foundation

    extension AssistantSettings {
        /// Debug snapshots get a disposable executable with a fixed reply. Both
        /// discovery roots are private, even if the Mac also has Claude Code.
        public func installClaudeFixture() throws -> URL {
            let files = FileManager.default
            let home = files.temporaryDirectory.appending(path: UUID().uuidString)
            try files.createDirectory(
                at: home, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
            do {
                let file = home.appending(path: ".local/bin/claude")
                try files.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
                try Self.fixture.write(to: file, atomically: true, encoding: .utf8)
                try files.setAttributes([.posixPermissions: 0o700], ofItemAtPath: file.path)
                offerInstalledClaudeCode(home: home, systemRoot: home, environment: [:])
                guard claudeCodePath == file.path else { throw CLIError.configuration }
                return home
            } catch {
                try? files.removeItem(at: home)
                throw error
            }
        }

        private static let fixture = #"""
            #!/bin/sh
            set -eu
            if [ "$1" = auth ] && [ "$2" = status ]; then
                echo '{"loggedIn":true,"authMethod":"claude.ai","apiProvider":"firstParty"}'
                exit
            fi
            receive() { IFS= read -r line || exit 0; }
            respond() {
                printf '{"type":"control_response","response":{"subtype":"success","request_id":"%s","response":%s}}\n' "$1" "$2"
            }
            receive
            respond initialize '{"account":{"tokenSource":"claude.ai","apiProvider":"firstParty"},"models":[{"value":"fixture","resolvedModel":"fixture","displayName":"Fixture"}]}'
            receive
            respond get_hooks_listing '{"policy":{"allDisabled":true,"policyHookCount":0},"safeMode":{}}'
            receive
            respond mcp_status '{"mcpServers":[]}'
            receive
            respond set_model '{"model":"fixture"}'
            receive
            case "$line" in
                *PRIOR_CHAT_918A*|*image/jpeg*) exit 1 ;;
                *"Reply with the word hello."*) ;;
                *) exit 1 ;;
            esac
            echo '{"type":"system","subtype":"init","model":"fixture","tools":[],"mcp_servers":[],"skills":[],"plugins":[]}'
            printf '%s\n' '{"type":"stream_event","event":{"type":"content_block_delta","delta":{"type":"text_delta","text":"done \"Hello\""}}}'
            echo '{"type":"result","subtype":"success","is_error":false,"stop_reason":"end_turn"}'
            """#
    }
#endif
