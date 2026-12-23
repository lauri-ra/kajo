# Local observation transport

The `KajoAgents` target defines `ObservationEnvelope` and validates provider JSON.
The `KajoIPC` target owns Darwin socket I/O and has no AppKit dependency. The
app delegate starts and stops one `ObservationListener`, stamps each envelope
with its receipt time, and hands it to `AgentIngest` on the main queue, which
picks the ingest for the provider. The resulting events go to `AttentionStore`.
Payloads are not persisted.

Antigravity's hooks do not say that a tool call waits for approval. For those,
`AntigravityStepWatcher` reads the step's status from Antigravity's own database
while the call is open, and reports through the same ingest.

## Version 1 wire format

Each stream connection carries one frame: a four-byte unsigned big-endian byte
count followed by that many UTF-8 JSON bytes. The JSON limit is 65,536 bytes,
excluding the prefix. There is no acknowledgment or decision response. A
successful write does not guarantee ingestion; delivery is best-effort.

```json
{
  "protocolVersion": 1,
  "provider": "claudeCode",
  "payload": {
    "hook_event_name": "SessionStart",
    "session_id": "local-test",
    "cwd": "/tmp/example",
    "transcript_path": "/tmp/example-transcript.jsonl"
  }
}
```

Providers are `claudeCode`, `codex`, `gemini`, and `antigravity`; payload must be an object. An optional
`locator` says where the session runs. The client fills it from its environment
when wrapping a raw payload, and a malformed one is ignored. It also names the
agent's process, the first one above the hook that is not a shell, so that Kajo
notices when an agent ends without saying so. Unknown
envelope fields and provider payload fields are accepted. Malformed JSON,
unsupported versions/providers, empty frames, and oversized frames close only
that connection. Extra bytes after the first frame are discarded.

The listener accepts at most 16 simultaneous connections. Each connection has
one second to deliver a complete frame; partial reads do not reset its deadline.
The client has a 250 ms I/O budget including stdin, connection, and writes. It
never waits for a response. Executable startup is outside this I/O budget.

## Endpoint ownership

The default path is
`~/Library/Application Support/com.lauri-ra.Kajo/kajo.sock`. Its directory must
belong to the current user and allow no group/other access (created as `0700`);
the socket is `0600`. Both ends verify the peer UID. Unexpected files,
symlinks, unsafe permissions, and paths too long for `sockaddr_un` are rejected.

A private `kajo.sock.lock` file serializes listener ownership. Only the lock
holder may remove a stale socket. Shutdown removes the socket it created,
but retains the lock file so future launches lock the same inode. This is not
a security boundary against other code already running as the same user.

## Local client

With Kajo running, pipe either a raw provider hook payload with `--provider` or
a complete envelope without it:

```sh
KajoKit/.build/debug/kajo-observe --provider claudeCode < KajoKit/Tests/Fixtures/ClaudeCode/session-start.json
swift run --package-path KajoKit kajo-observe < /tmp/kajo-observation.json
```

When `--provider` is supplied, the CLI expects a bare JSON object on stdin, up to
4 MiB, and wraps it into a version 1 `ObservationEnvelope` before framing. If the
result is over the message limit, the tool's answer is left out and long texts are
cut. Without `--provider`, it expects a complete envelope on stdin.
For repeated hook calls without SwiftPM startup, invoke a built `kajo-observe`
binary directly. An optional `--socket /path/to/kajo.sock` selects a test
listener with the same permissions requirements. The client writes nothing to
stdout or stderr and exits successfully even if flags or input are invalid, the
app is absent, the connection stalls, or delivery fails.

The app bundles this client at `Kajo.app/Contents/Helpers/kajo-observe`. The
Agents tab in Settings installs, repairs, and removes hooks that call it,
and can send a test observation through it.

Observations appear in the attention queue alongside simulated
sessions; the simulator's reset clears both.
