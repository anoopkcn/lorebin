# Zig 0.17.1 cannot send HTTP over a Unix socket through std.http.Client, and oversized socket paths overflow on macOS

- TYPE: fact
- CREATED: 2026-12-19T01:50:17.251Z
- UPDATED: 2026-12-19T01:50:17.251Z
- TAGS: serve, zig
- FILES: src/share.zig
- ACTION: {"id":"n5d67gnmfbhs","action":"create","statement":"eb616708fcb6b05aa344326132e4787e7b736a4298793f4c75b5ee8d215eeddd","created":{"at":"2026-12-19T01:50:17.251Z"},"data":{}}

The Unix socket transport for serve and project join (unix:PATH) therefore does two things itself in src/share.zig. The client writes its single POST by hand over UnixAddress.connect and parses the reply with std.http.Reader and std.http.Client.Response.Head.parse. Both sides reject a path longer than sun_path minus one with SocketPathTooLong before it reaches the standard library.

The server holds PATH.lock for its lifetime, removes an existing file at PATH only if it is a socket, and sets the socket to mode 0600. Tokens are unchanged. tests/coordination.sh covers join, claim, a second server, a stale socket, a non-socket file and the default path on macOS arm64. A local byte relay stood in for SSH forwarding in a manual check. Real SSH forwarding, Linux and Windows were not run.

## Applicability

Zig 0.17.1 standard library. Recheck both points after a Zig upgrade.

## Evidence

std.http.Client.connectUnix calls Io.net.connectUnixSocket, which does not exist in lib/std/Io/net.zig, and Connection.Plain.create is private. Io.net.UnixAddress.max_len is 108 on every non-Windows system, while addressUnixToPosix in Io/Threaded.zig copies the path into sun_path without a length check and macOS has a 104-byte sun_path.
