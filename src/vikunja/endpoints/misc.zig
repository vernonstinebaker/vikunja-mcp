const std = @import("std");
const http = @import("client");
const mcp = @import("mcp");
const params_mod = @import("params");
const Client = http.Client;
const json = std.json;

const intParam = params_mod.intParam;
const strParam = params_mod.strParam;

// ============================================================================
// Types
// ============================================================================

pub const APIToken = struct {
    id: i64,
    title: []const u8,
    token: ?[]const u8 = null,
    expires_at: ?[]const u8 = null,
    created: ?[]const u8 = null,
};

pub const APITokenCreate = struct {
    title: []const u8,
    expires_at: ?[]const u8 = null,
    permissions: ?[]const u8 = null,
};

// ============================================================================
// API Functions — all return arena-owned []u8 (raw JSON body).
// ============================================================================

pub fn getInfo(arena: std.mem.Allocator, client: *Client) ![]u8 {
    return client.get(arena, "/info");
}

pub fn listUsers(arena: std.mem.Allocator, client: *Client, s: ?[]const u8) ![]u8 {
    if (s) |search| {
        const encoded = try encodeQuery(arena, search);
        const path = try std.fmt.allocPrint(arena, "/users?s={s}", .{encoded});
        return client.get(arena, path);
    }
    return client.get(arena, "/users");
}

pub fn listTokens(arena: std.mem.Allocator, client: *Client) ![]u8 {
    return client.get(arena, "/tokens");
}

pub fn createToken(arena: std.mem.Allocator, client: *Client, token: APITokenCreate) ![]u8 {
    const body = try std.json.Stringify.valueAlloc(arena, token, .{});
    return client.put(arena, "/tokens", body);
}

pub fn deleteToken(arena: std.mem.Allocator, client: *Client, token_id: i64) !void {
    var path_buf: [64]u8 = undefined;
    const path = try std.fmt.bufPrint(&path_buf, "/tokens/{}", .{token_id});
    try client.delete(arena, path);
}

fn encodeQuery(arena: std.mem.Allocator, raw: []const u8) ![]u8 {
    var out: std.ArrayList(u8) = .empty;
    var aw: std.Io.Writer.Allocating = .fromArrayList(arena, &out);
    errdefer aw.deinit();
    try std.Uri.Component.formatQuery(.{ .raw = raw }, &aw.writer);
    return aw.toOwnedSlice();
}

// ============================================================================
// MCP Tool Definitions
// ============================================================================

pub const tools = [_]mcp.Server.Tool{
    .{
        .name = "vikunja_get_info",
        .description = "Get Vikunja instance info: version, frontend URL, motd, and various settings. Useful for diagnostics and verifying connectivity.",
        .input_schema = "{}",
        .handler = handleGetInfo,
    },
    .{
        .name = "vikunja_list_users",
        .description = "List or search Vikunja users (useful for resolving user IDs from names/usernames).",
        .input_schema =
        \\{"type":"object","properties":{"s":{"type":"string","description":"Search string (username, name, or email substring)"}}}
        ,
        .handler = handleListUsers,
    },
    .{
        .name = "vikunja_list_tokens",
        .description = "List API tokens owned by the current user",
        .input_schema = "{}",
        .handler = handleListTokens,
    },
    .{
        .name = "vikunja_create_token",
        .description = "Create a new API token for the current user. Returns the token value ONCE — save it immediately.",
        .input_schema =
        \\{"type":"object","properties":{"title":{"type":"string","description":"A human-readable name for this token"},"expires_at":{"type":"string","description":"Optional RFC3339 expiry"},"permissions":{"type":"string","description":"Optional JSON-encoded permissions object (advanced)"}},"required":["title"]}
        ,
        .handler = handleCreateToken,
    },
    .{
        .name = "vikunja_delete_token",
        .description = "Delete one of the current user's API tokens",
        .input_schema =
        \\{"type":"object","properties":{"token_id":{"type":"integer"}},"required":["token_id"]}
        ,
        .handler = handleDeleteToken,
    },
};

// ============================================================================
// Handlers
// ============================================================================

fn handleGetInfo(arena: std.mem.Allocator, client: *Client, params: json.Value) ![]const u8 {
    _ = params;
    return getInfo(arena, client);
}

fn handleListUsers(arena: std.mem.Allocator, client: *Client, params: json.Value) ![]const u8 {
    const s = strParam(params, "s");
    return listUsers(arena, client, s);
}

fn handleListTokens(arena: std.mem.Allocator, client: *Client, params: json.Value) ![]const u8 {
    _ = params;
    return listTokens(arena, client);
}

fn handleCreateToken(arena: std.mem.Allocator, client: *Client, params: json.Value) ![]const u8 {
    const title = strParam(params, "title") orelse return error.MissingParam;
    const req: APITokenCreate = .{
        .title = title,
        .expires_at = strParam(params, "expires_at"),
        .permissions = strParam(params, "permissions"),
    };
    return createToken(arena, client, req);
}

fn handleDeleteToken(arena: std.mem.Allocator, client: *Client, params: json.Value) ![]const u8 {
    const token_id = intParam(params, "token_id") orelse return error.MissingParam;
    try deleteToken(arena, client, token_id);
    return arena.dupe(u8, "true");
}

// ============================================================================
// Tests
// ============================================================================

test "APITokenCreate serializes correctly" {
    const allocator = std.testing.allocator;
    const token: APITokenCreate = .{
        .title = "CI deploy bot",
        .expires_at = "2027-01-01T00:00:00Z",
    };
    const json_str = try std.json.Stringify.valueAlloc(allocator, token, .{});
    defer allocator.free(json_str);
    try std.testing.expect(std.mem.indexOf(u8, json_str, "CI deploy bot") != null);
    try std.testing.expect(std.mem.indexOf(u8, json_str, "2027-01-01") != null);
}
