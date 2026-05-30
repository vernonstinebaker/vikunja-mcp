const std = @import("std");
const mcp = @import("mcp");
const endpoints = @import("endpoints");

pub const std_options: std.Options = .{
    .log_level = .info,
};

pub fn main(init: std.process.Init) !void {
    const allocator = std.heap.smp_allocator;
    const io = init.io;

    var stderr_buf: [256]u8 = undefined;
    var stderr_writer = std.Io.File.stderr().writer(io, &stderr_buf);
    const stderr = &stderr_writer.interface;

    const base_url = init.environ_map.get("VIKUNJA_URL") orelse {
        try stderr.writeAll("VIKUNJA_URL environment variable not set\n");
        try stderr.flush();
        return error.MissingEnvVar;
    };

    const token = init.environ_map.get("VIKUNJA_TOKEN") orelse {
        try stderr.writeAll("VIKUNJA_TOKEN environment variable not set\n");
        try stderr.flush();
        return error.MissingEnvVar;
    };

    // Start MCP server
    var server = try mcp.Server.init(allocator, base_url, token);
    defer server.deinit();

    try server.registerTools(endpoints.all_tools);
    try server.run(io);
}

// ============================================================================
// Tests
// ============================================================================

test "main imports compile" {
    _ = mcp;
    _ = endpoints;
}
