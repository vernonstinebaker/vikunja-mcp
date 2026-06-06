const std = @import("std");
const http = @import("client");
const mcp = @import("mcp");
const params_mod = @import("params");
const Client = http.Client;
const json = std.json;

const intParam = params_mod.intParam;
const strParam = params_mod.strParam;
const boolParam = params_mod.boolParam;

// ============================================================================
// Types
// ============================================================================

/// Team entity
pub const Team = struct {
    id: i64,
    name: []const u8,
    description: ?[]const u8,
    hex_color: ?[]const u8,
    is_public: bool,

    // Relations
    members: ?[]TeamMember,

    // Timestamps
    created: ?[]const u8,
    updated: ?[]const u8,
};

/// Create team request
pub const TeamCreate = struct {
    name: []const u8,
    description: ?[]const u8 = null,
    hex_color: ?[]const u8 = null,
    is_public: bool = false,
};

/// Update team request
pub const TeamUpdate = struct {
    name: ?[]const u8 = null,
    description: ?[]const u8 = null,
    hex_color: ?[]const u8 = null,
    is_public: ?bool = null,
};

/// Team member
pub const TeamMember = struct {
    id: i64,
    username: ?[]const u8,
    name: ?[]const u8,
    email: ?[]const u8,
    admin: ?bool,
    created: ?[]const u8,
};

/// Add member request
pub const TeamMemberAdd = struct {
    username: []const u8,
    admin: bool = false,
};

// ============================================================================
// API Functions — all return arena-owned []u8 (raw JSON body).
// ============================================================================

/// List all teams — returns raw JSON body
pub fn listTeams(arena: std.mem.Allocator, client: *Client) ![]u8 {
    return client.get(arena, "/teams");
}

/// Get a team by ID — returns raw JSON body
pub fn getTeam(arena: std.mem.Allocator, client: *Client, id: i64) ![]u8 {
    var path_buf: [64]u8 = undefined;
    const path = try std.fmt.bufPrint(&path_buf, "/teams/{}", .{id});
    return client.get(arena, path);
}

/// Create a team — returns raw JSON body
pub fn createTeam(arena: std.mem.Allocator, client: *Client, team: TeamCreate) ![]u8 {
    const body = try std.json.Stringify.valueAlloc(arena, team, .{});
    return client.put(arena, "/teams", body);
}

/// Update a team — returns raw JSON body
pub fn updateTeam(arena: std.mem.Allocator, client: *Client, id: i64, update: TeamUpdate) ![]u8 {
    var path_buf: [64]u8 = undefined;
    const path = try std.fmt.bufPrint(&path_buf, "/teams/{}", .{id});
    const body = try std.json.Stringify.valueAlloc(arena, update, .{});
    return client.post(arena, path, body);
}

/// Delete a team
pub fn deleteTeam(arena: std.mem.Allocator, client: *Client, id: i64) !void {
    var path_buf: [64]u8 = undefined;
    const path = try std.fmt.bufPrint(&path_buf, "/teams/{}", .{id});
    try client.delete(arena, path);
}

/// Add member to team — returns raw JSON body
pub fn addTeamMember(arena: std.mem.Allocator, client: *Client, team_id: i64, member: TeamMemberAdd) ![]u8 {
    var path_buf: [64]u8 = undefined;
    const path = try std.fmt.bufPrint(&path_buf, "/teams/{}/members", .{team_id});
    const body = try std.json.Stringify.valueAlloc(arena, member, .{});
    return client.put(arena, path, body);
}

/// Remove member from team
pub fn removeTeamMember(arena: std.mem.Allocator, client: *Client, team_id: i64, username: []const u8) !void {
    var path_buf: [128]u8 = undefined;
    const path = try std.fmt.bufPrint(&path_buf, "/teams/{}/members/{s}", .{ team_id, username });
    try client.delete(arena, path);
}

// ============================================================================
// MCP Tool Definitions
// ============================================================================

pub const tools = [_]mcp.Server.Tool{
    .{
        .name = "vikunja_manage_team",
        .description = "Manage teams: list all, get by ID, create, update, or delete",
        .input_schema =
        \\{"type":"object","properties":{"action":{"type":"string","enum":["list","get","create","update","delete"]},"id":{"type":"integer","description":"Team ID (required for get/update/delete)"},"name":{"type":"string"},"description":{"type":"string"},"is_public":{"type":"boolean"}},"required":["action"]}
        ,
        .handler = handleManageTeam,
    },
    .{
        .name = "vikunja_manage_team_member",
        .description = "Manage team members: list, add, or remove",
        .input_schema =
        \\{"type":"object","properties":{"action":{"type":"string","enum":["list","add","remove"]},"team_id":{"type":"integer"},"username":{"type":"string","description":"Username (required for add/remove)"},"admin":{"type":"boolean","description":"Set admin status (for add)"}},"required":["action","team_id"]}
        ,
        .handler = handleManageTeamMember,
    },
};

// ============================================================================
// Handlers
// ============================================================================

fn handleManageTeam(arena: std.mem.Allocator, client: *Client, params: json.Value) ![]const u8 {
    const action = strParam(params, "action") orelse return error.MissingParam;
    if (std.mem.eql(u8, action, "list")) {
        return listTeams(arena, client);
    } else if (std.mem.eql(u8, action, "get")) {
        const id = intParam(params, "id") orelse return error.MissingParam;
        return getTeam(arena, client, id);
    } else if (std.mem.eql(u8, action, "create")) {
        const name = strParam(params, "name") orelse return error.MissingParam;
        const req: TeamCreate = .{
            .name = name,
            .description = strParam(params, "description"),
        };
        return createTeam(arena, client, req);
    } else if (std.mem.eql(u8, action, "update")) {
        const id = intParam(params, "id") orelse return error.MissingParam;
        const req: TeamUpdate = .{
            .name = strParam(params, "name"),
            .description = strParam(params, "description"),
            .is_public = boolParam(params, "is_public"),
        };
        return updateTeam(arena, client, id, req);
    } else if (std.mem.eql(u8, action, "delete")) {
        const id = intParam(params, "id") orelse return error.MissingParam;
        try deleteTeam(arena, client, id);
        return arena.dupe(u8, "true");
    }
    return error.InvalidParam;
}

fn handleManageTeamMember(arena: std.mem.Allocator, client: *Client, params: json.Value) ![]const u8 {
    const action = strParam(params, "action") orelse return error.MissingParam;
    const team_id = intParam(params, "team_id") orelse return error.MissingParam;
    if (std.mem.eql(u8, action, "list")) {
        const team = getTeam(arena, client, team_id) catch |err| switch (err) {
            error.Forbidden => return error.TeamAccessDenied,
            error.NotFound => return error.NotFound,
            else => return err,
        };
        const parsed = try std.json.parseFromSlice(json.Value, arena, team, .{});
        if (parsed.value != .object) return error.InvalidResponse;
        const members = parsed.value.object.get("members") orelse return arena.dupe(u8, "[]");
        return std.json.Stringify.valueAlloc(arena, members, .{});
    } else if (std.mem.eql(u8, action, "add")) {
        const username = strParam(params, "username") orelse return error.MissingParam;
        const admin = boolParam(params, "admin") orelse false;
        const req: TeamMemberAdd = .{ .username = username, .admin = admin };
        return addTeamMember(arena, client, team_id, req);
    } else if (std.mem.eql(u8, action, "remove")) {
        const username = strParam(params, "username") orelse return error.MissingParam;
        try removeTeamMember(arena, client, team_id, username);
        return arena.dupe(u8, "true");
    }
    return error.InvalidParam;
}

// ============================================================================
// Tests
// ============================================================================

test "TeamCreate serializes correctly" {
    const allocator = std.testing.allocator;
    const team: TeamCreate = .{
        .name = "Engineering",
        .description = "Engineering team",
    };

    const json_str = try std.json.Stringify.valueAlloc(allocator, team, .{});
    defer allocator.free(json_str);

    try std.testing.expect(std.mem.indexOf(u8, json_str, "Engineering") != null);
}
