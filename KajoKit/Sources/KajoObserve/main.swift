import KajoIPC

// A local transport client, before provider mapping and hook installation.
// No output, no decision response, and success even when an observation drops.
let arguments = Array(CommandLine.arguments.dropFirst())
if arguments.isEmpty {
    ObservationClient.forwardStandardInput()
} else if arguments.count == 2, arguments[0] == "--socket" {
    ObservationClient.forwardStandardInput(socketPath: arguments[1])
}
