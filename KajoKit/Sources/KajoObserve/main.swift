import KajoIPC
import KajoAgents

// A local hook and transport client. No output, no decision response, and exit
// status zero even when flags are wrong, input is invalid, or an observation drops.
func parseArguments(_ arguments: ArraySlice<String>) -> (provider: AgentProvider?, socketPath: String)? {
    var provider: AgentProvider?
    var socketPath: String?
    var remaining = arguments
    while let flag = remaining.popFirst() {
        guard let value = remaining.popFirst(), !value.isEmpty else { return nil }
        switch flag {
        case "--provider" where provider == nil:
            guard let parsed = AgentProvider(rawValue: value) else { return nil }
            provider = parsed
        case "--socket" where socketPath == nil:
            socketPath = value
        default:
            return nil
        }
    }
    return (provider, socketPath ?? ObservationEndpoint.defaultSocketPath)
}

if let options = parseArguments(CommandLine.arguments.dropFirst()) {
    ObservationClient.forwardStandardInput(provider: options.provider, socketPath: options.socketPath)
}
