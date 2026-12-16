# ToolTalk Swift migration

The legacy implementation remains in `cde/lib/tt` (and the user's parallel
copy in `libs/tt`). This package is additive until protocol and API parity are
proven. Do not replace `libtt`, `ttsession`, or the default ToolTalk commands
with this package yet.

## Migration coverage

| Area | Swift status | Compatibility still required |
| --- | --- | --- |
| Message, pattern, and status model | Initial native model in `Sources/ToolTalkSwift` | Match all `Tt_message`, `Tt_pattern`, scope, state, and status semantics |
| Session broker | `ToolTalkRPCProtocol.swift` defines the legacy RPC IDs, XDR scalar/opaque and standard RPC strings, CDE `_Tt_string` with its nullable signed length and raw-byte form, legacy bstrings, ONC RPC v2 call/reply framing, record markers, and `/tmp/.TT…` socket naming. `ToolTalkRPCArguments.swift` ports procid and FD-channel argument layout and CDE's base-64 process-key generator. `ToolTalkRPCClient` and `ToolTalkRPCServer` provide persistent AF_UNIX RPC connections, `NULLPROC`, session verification, and `ALLOC_PROCID_KEY`; the server can validate configured binary ICEAUTH cookies or AUTH_SYS UIDs, and procedure errors distinguish unavailable procedures, invalid XDR arguments, and server failures. | Remaining operational procedure payloads/dispatch, `JOIN_SESSION`/`SET_FD_CHANNEL` state and signaling, ICEAUTH file/cookie lifecycle and default policy, end-to-end session discovery, process tree, TT_START, queueing, timeouts, tracing |
| `libtt` client API | Not migrated | Export and implement the complete `cde/include/Tt/tt_c.h` C ABI, preserving handles, errors, memory ownership, callbacks, and wire protocol |
| `tttk` / Desktop Services | Not migrated | Port `cde/include/Tt/tttk.h` APIs, file notices, actions, help, DnD, and media/document message sets |
| Type database and compiler | Not migrated | Parse and emit the existing XDR format; preserve ptype/otype matching and startup definitions |
| Object database | Not migrated | Port `rpc.ttdbserverd`, object metadata, locking, recovery, and `mini_isam` storage compatibility |
| Administrative tools | Not migrated | Port `ttauth`, `tttrace`, `tttar`, `dbck`, and shell helpers |
| CDE clients | Not migrated | Integrate Swift ToolTalk clients into `dtsession`, `dtwm`, `dtfile`, `dtpad`, panel/actions, and keep legacy C clients working during transition |

The exact C API replacement gate is tracked in [C_API_COVERAGE.md](C_API_COVERAGE.md):
it currently inventories all 221 exported declarations from `tt_c.h` as pending.

The legacy socket contract is documented in
`cde/lib/tt/lib/mp/mp_rpc_interface.h` and implemented by `clnt_vc` over the
session's AF_UNIX endpoint. The compatibility target is the ONC RPC v2/XDR
wire format, including its record-marking fragments. The existing JSON broker
is only an interim Swift prototype and is not wire-compatible with legacy
`libtt` clients.

## Initial Swift broker wire protocol

The first broker milestone uses length-prefixed JSON over a permission-restricted
Linux/Unix `AF_UNIX` stream socket. The bus itself does not use X11 selections,
properties, or X11 client messages. Clients discover the endpoint from
`TOOLTALK_SOCKET`; otherwise both daemon and client use the same per-user
`XDG_RUNTIME_DIR` path, falling back to `~/.tt/session.sock`. It supports process registration, operation/class/file
patterns, notices, requests, replies, and disconnect cleanup. This is a new
Swift-to-Swift transport and is intentionally not presented as compatible with
the historical ToolTalk XDR transport. Legacy interoperability requires the
next protocol-porting milestone before this broker can become the default.
Remote-host routing can use a separate authenticated `AF_INET` transport later;
local communication remains on the Unix-domain socket.

## Completion gates

1. Port the protocol and C API while preserving the original public headers and
   client behavior.
2. Port type loading, auto-start, authorization, file/object database, and
   administrative tools.
3. Move CDE Swift clients to the native API and verify mixed Swift/C sessions.
4. Make `make` and `make install` produce/install the Swift implementation by
   default only after mixed-client interoperability and restart/session behavior
   pass the compatibility suite.
