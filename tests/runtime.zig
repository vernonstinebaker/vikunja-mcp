const std = @import("std");
const mcp = @import("mcp");

fn createPipe() ![2]std.posix.fd_t {
    var fds: [2]std.posix.fd_t = undefined;
    switch (std.posix.errno(std.posix.system.pipe(&fds))) {
        .SUCCESS => return fds,
        .FAULT => unreachable,
        .INVAL => unreachable,
        .MFILE => return error.ProcessFdQuotaExceeded,
        .NFILE => return error.SystemFdQuotaExceeded,
        else => return error.Unexpected,
    }
}

const MockServerState = struct {
    ready: std.atomic.Value(bool) = std.atomic.Value(bool).init(false),
    port: u16 = 0,
    stop: std.atomic.Value(bool) = std.atomic.Value(bool).init(false),
};

const MockServerHandle = struct {
    thread: std.Thread,
    state: *MockServerState,

    fn baseUrl(self: *const MockServerHandle, allocator: std.mem.Allocator) ![]u8 {
        return std.fmt.allocPrint(allocator, "http://127.0.0.1:{d}", .{self.state.port});
    }

    fn deinit(self: *MockServerHandle) void {
        self.state.stop.store(true, .monotonic);

        var threaded = std.Io.Threaded.init(std.testing.allocator, .{});
        defer threaded.deinit();
        const io = threaded.io();

        const address = std.Io.net.IpAddress.parse("127.0.0.1", self.state.port) catch null;
        if (address) |addr| {
            const poke = addr.connect(io, .{ .mode = .stream }) catch null;
            if (poke) |stream| stream.close(io);
        }

        self.thread.join();
        std.testing.allocator.destroy(self.state);
    }
};

fn spawnMockServer() !MockServerHandle {
    const state = try std.testing.allocator.create(MockServerState);
    state.* = .{};

    const thread = try std.Thread.spawn(.{}, mockServerMain, .{state});
    while (!state.ready.load(.acquire)) {
        std.Thread.yield() catch {};
    }
    return .{ .thread = thread, .state = state };
}

fn mockServerMain(state: *MockServerState) !void {
    const allocator = std.heap.smp_allocator;
    var threaded = std.Io.Threaded.init(allocator, .{});
    defer threaded.deinit();
    const io = threaded.io();

    var listen_addr = std.Io.net.IpAddress{ .ip4 = .loopback(0) };
    var server = try listen_addr.listen(io, .{ .reuse_address = true });
    defer server.deinit(io);

    state.port = server.socket.address.getPort();
    state.ready.store(true, .release);

    while (!state.stop.load(.monotonic)) {
        var stream = server.accept(io) catch |err| switch (err) {
            error.Canceled => return,
            else => return err,
        };
        defer stream.close(io);

        var read_buf: [4096]u8 = undefined;
        var reader = stream.reader(io, &read_buf);
        const body = (try readHttpHead(allocator, &reader.interface)) orelse {
            if (state.stop.load(.monotonic)) break;
            continue;
        };
        defer allocator.free(body);

        const response_body = if (std.mem.indexOf(u8, body, "GET /api/v1/user ")) |_|
            "{\"id\":2,\"username\":\"vds\",\"email\":\"vds@example.com\"}"
        else if (std.mem.indexOf(u8, body, "GET /api/v1/tasks?page=1&per_page=50 ")) |_|
            "[{\"id\":1},{\"id\":2}]"
        else if (std.mem.indexOf(u8, body, "GET /api/v1/tasks?page=2&per_page=50 ")) |_|
            "[]"
        else if (std.mem.indexOf(u8, body, "GET /api/v1/projects/4 ")) |_|
            "{\"id\":4,\"title\":\"Workstream Board\"}"
        else if (std.mem.indexOf(u8, body, "GET /api/v1/projects/4/views ")) |_|
            \\[{"id":6,"title":"Main Board","view_kind":"kanban"}]
        else if (std.mem.indexOf(u8, body, "GET /api/v1/projects/4/views/6/tasks ")) |_|
            \\[{"id":12,"title":"To-Do","count":3,"tasks":[{"id":1},{"id":2},{"id":3}]},
            \\{"id":13,"title":"Doing","count":2,"tasks":[{"id":4},{"id":5}]},
            \\{"id":14,"title":"Done","count":8,"tasks":[]}]
        else
            "{\"error\":\"not found\"}";

        const status_line = if (std.mem.eql(u8, response_body, "{\"error\":\"not found\"}"))
            "HTTP/1.1 404 Not Found\r\n"
        else
            "HTTP/1.1 200 OK\r\n";

        var write_buf: [4096]u8 = undefined;
        var writer = stream.writer(io, &write_buf);
        try writer.interface.print(
            "{s}Content-Type: application/json\r\nContent-Length: {d}\r\nConnection: close\r\n\r\n{s}",
            .{ status_line, response_body.len, response_body },
        );
        try writer.interface.flush();
    }
}

fn readHttpHead(allocator: std.mem.Allocator, reader: *std.Io.Reader) !?[]u8 {
    var buf = std.ArrayList(u8).empty;
    defer buf.deinit(allocator);

    while (true) {
        const byte = reader.takeByte() catch |err| switch (err) {
            error.EndOfStream => {
                if (buf.items.len == 0) return null;
                return error.EndOfStream;
            },
            else => return err,
        };
        try buf.append(allocator, byte);
        if (std.mem.endsWith(u8, buf.items, "\r\n\r\n") or std.mem.endsWith(u8, buf.items, "\n\n")) {
            const owned = try buf.toOwnedSlice(allocator);
            return owned;
        }
    }
}

fn makeServer(allocator: std.mem.Allocator, base_url: []const u8) !mcp.Server {
    var server = try mcp.Server.init(allocator, base_url, "test-token");
    try server.registerTools(@import("endpoints").all_tools);
    return server;
}

fn readResponseLine(allocator: std.mem.Allocator, io: std.Io, file: std.Io.File) ![]u8 {
    var buf: [4096]u8 = undefined;
    var reader = file.readerStreaming(io, &buf);
    const line = try reader.interface.takeDelimiterExclusive('\n');
    return allocator.dupe(u8, line);
}

fn extractToolText(allocator: std.mem.Allocator, response: []const u8) ![]u8 {
    const parsed = try std.json.parseFromSlice(std.json.Value, allocator, response, .{});
    defer parsed.deinit();

    const root = parsed.value;
    if (root != .object) return error.InvalidResponse;
    const result = root.object.get("result") orelse return error.InvalidResponse;
    if (result != .object) return error.InvalidResponse;
    const content = result.object.get("content") orelse return error.InvalidResponse;
    if (content != .array or content.array.items.len == 0) return error.InvalidResponse;
    const first = content.array.items[0];
    if (first != .object) return error.InvalidResponse;
    const text = first.object.get("text") orelse return error.InvalidResponse;
    if (text != .string) return error.InvalidResponse;
    return allocator.dupe(u8, text.string);
}

test "runtime: runLoop handles multiple live HTTP-backed requests without EOF" {
    var mock = try spawnMockServer();
    defer mock.deinit();

    const allocator = std.testing.allocator;
    const base_url = try mock.baseUrl(allocator);
    defer allocator.free(base_url);

    var server = try makeServer(allocator, base_url);
    defer server.deinit();

    var threaded = std.Io.Threaded.init(allocator, .{});
    defer threaded.deinit();
    const io = threaded.io();

    const stdin_pipe = try createPipe();
    const stdout_pipe = try createPipe();

    const stdin_read = std.Io.File{ .handle = stdin_pipe[0], .flags = .{ .nonblocking = false } };
    const stdin_write = std.Io.File{ .handle = stdin_pipe[1], .flags = .{ .nonblocking = false } };
    const stdout_read = std.Io.File{ .handle = stdout_pipe[0], .flags = .{ .nonblocking = false } };
    const stdout_write = std.Io.File{ .handle = stdout_pipe[1], .flags = .{ .nonblocking = false } };
    defer stdout_read.close(io);

    const worker = try std.Thread.spawn(.{}, runServerLoopThread, .{ &server, io, stdin_read, stdout_write });

    var write_buf: [4096]u8 = undefined;
    var stdin_writer = stdin_write.writerStreaming(io, &write_buf);

    try stdin_writer.interface.writeAll("{\"jsonrpc\":\"2.0\",\"id\":\"1\",\"method\":\"initialize\",\"params\":{\"protocolVersion\":\"2024-11-05\",\"capabilities\":{},\"clientInfo\":{\"name\":\"runtime-test\",\"version\":\"1.0\"}}}\n");
    try stdin_writer.interface.flush();
    const init_response = try readResponseLine(allocator, io, stdout_read);
    defer allocator.free(init_response);
    try std.testing.expect(std.mem.indexOf(u8, init_response, "vikunja-mcp") != null);

    try stdin_writer.interface.writeAll("{\"jsonrpc\":\"2.0\",\"id\":\"2\",\"method\":\"tools/call\",\"params\":{\"name\":\"vikunja_get_current_user\",\"arguments\":{}}}\n");
    try stdin_writer.interface.flush();
    const user_response = try readResponseLine(allocator, io, stdout_read);
    defer allocator.free(user_response);
    const user_text = try extractToolText(allocator, user_response);
    defer allocator.free(user_text);
    try std.testing.expect(std.mem.indexOf(u8, user_text, "\"username\":\"vds\"") != null);

    try stdin_writer.interface.writeAll("{\"jsonrpc\":\"2.0\",\"id\":\"3\",\"method\":\"tools/call\",\"params\":{\"name\":\"vikunja_count_tasks\",\"arguments\":{}}}\n");
    try stdin_writer.interface.flush();
    const count_response = try readResponseLine(allocator, io, stdout_read);
    defer allocator.free(count_response);
    const count_text = try extractToolText(allocator, count_response);
    defer allocator.free(count_text);
    try std.testing.expectEqualStrings("2", count_text);

    // Exercise vikunja_describe_project end-to-end against the mock server.
    // The mock returns 3 buckets (3 + 2 + 8 = 13 tasks). The tool should
    // produce a per-bucket summary + totals line.
    try stdin_writer.interface.writeAll("{\"jsonrpc\":\"2.0\",\"id\":\"4\",\"method\":\"tools/call\",\"params\":{\"name\":\"vikunja_describe_project\",\"arguments\":{\"project_id\":4}}}\n");
    try stdin_writer.interface.flush();
    const describe_response = try readResponseLine(allocator, io, stdout_read);
    defer allocator.free(describe_response);
    const describe_text = try extractToolText(allocator, describe_response);
    defer allocator.free(describe_text);

    // We use escaped JSON, so the output text will contain escaped quotes
    // and newlines. Look for the substance.
    try std.testing.expect(std.mem.indexOf(u8, describe_text, "Workstream Board") != null);
    try std.testing.expect(std.mem.indexOf(u8, describe_text, "To-Do") != null);
    try std.testing.expect(std.mem.indexOf(u8, describe_text, "Doing") != null);
    try std.testing.expect(std.mem.indexOf(u8, describe_text, "Done") != null);
    try std.testing.expect(std.mem.indexOf(u8, describe_text, "13 tasks") != null);
    try std.testing.expect(std.mem.indexOf(u8, describe_text, "3 buckets") != null);

    stdin_write.close(io);
    worker.join();
}

fn runServerLoopThread(server: *mcp.Server, io: std.Io, stdin_file: std.Io.File, stdout_file: std.Io.File) !void {
    defer stdout_file.close(io);
    defer stdin_file.close(io);

    var stdin_buf: [4096]u8 = undefined;
    var stdout_buf: [4096]u8 = undefined;
    var reader = stdin_file.readerStreaming(io, &stdin_buf);
    var writer = stdout_file.writerStreaming(io, &stdout_buf);
    try server.runLoop(&reader.interface, &writer.interface);
}
