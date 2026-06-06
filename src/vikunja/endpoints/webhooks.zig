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

/// Webhook entity
pub const Webhook = struct {
    id: i64,
    project_id: i64,
    target_url: []const u8,
    secret: ?[]const u8,
    events: ?[][]const u8,
    is_active: bool,
    created: ?[]const u8,
    updated: ?[]const u8,
};

/// Create webhook request
pub const WebhookCreate = struct {
    target_url: []const u8,
    secret: ?[]const u8 = null,
    /// Event names: "task.created", "task.updated", "task.deleted",
    /// "task.completed", "project.updated", "project.deleted"
    events: ?[]const []const u8 = null,
};

/// Project share (public link)
pub const Share = struct {
    id: i64,
    project_id: i64,
    hash: []const u8,
    right: i64,
    password: ?[]const u8,
    sharing_type: ?i64,
    created: ?[]const u8,
    updated: ?[]const u8,
};

/// Create share request — right: 0=read, 1=write, 2=admin
pub const ShareCreate = struct {
    right: i64 = 0,
    password: ?[]const u8 = null,
};

// ============================================================================
// API Functions - Webhooks — all return arena-owned []u8 (raw JSON body).
// ============================================================================

/// List project webhooks — returns raw JSON body
pub fn listWebhooks(arena: std.mem.Allocator, client: *Client, project_id: i64) ![]u8 {
    var path_buf: [64]u8 = undefined;
    const path = try std.fmt.bufPrint(&path_buf, "/projects/{}/webhooks", .{project_id});
    return client.get(arena, path);
}

/// Create a webhook — returns raw JSON body
pub fn createWebhook(arena: std.mem.Allocator, client: *Client, project_id: i64, webhook: WebhookCreate) ![]u8 {
    var path_buf: [64]u8 = undefined;
    const path = try std.fmt.bufPrint(&path_buf, "/projects/{}/webhooks", .{project_id});
    const body = try std.json.Stringify.valueAlloc(arena, webhook, .{});
    return client.put(arena, path, body);
}

/// Update a webhook's events. Returns raw JSON body.
/// POST /projects/{id}/webhooks/{webhookID} — accepts {"events": [...]} in body.
/// The swagger omits the body parameter but the actual API accepts it.
pub fn updateWebhook(arena: std.mem.Allocator, client: *Client, project_id: i64, webhook_id: i64, events: []const []const u8) ![]u8 {
    var path_buf: [128]u8 = undefined;
    const path = try std.fmt.bufPrint(&path_buf, "/projects/{}/webhooks/{}", .{ project_id, webhook_id });
    const EventsRequest = struct { events: []const []const u8 };
    const body = try std.json.Stringify.valueAlloc(arena, EventsRequest{ .events = events }, .{});
    return client.post(arena, path, body);
}

/// Delete a webhook
pub fn deleteWebhook(arena: std.mem.Allocator, client: *Client, project_id: i64, webhook_id: i64) !void {
    var path_buf: [128]u8 = undefined;
    const path = try std.fmt.bufPrint(&path_buf, "/projects/{}/webhooks/{}", .{ project_id, webhook_id });
    try client.delete(arena, path);
}

/// List the available webhook event types — returns raw JSON body.
/// GET /webhooks/events
pub fn listWebhookEvents(arena: std.mem.Allocator, client: *Client) ![]u8 {
    return client.get(arena, "/webhooks/events");
}

// ============================================================================
// API Functions - Shares
// ============================================================================

/// List project shares — returns raw JSON body
pub fn listShares(arena: std.mem.Allocator, client: *Client, project_id: i64) ![]u8 {
    var path_buf: [64]u8 = undefined;
    const path = try std.fmt.bufPrint(&path_buf, "/projects/{}/shares", .{project_id});
    return client.get(arena, path);
}

/// Create a share link — returns raw JSON body
pub fn createShare(arena: std.mem.Allocator, client: *Client, project_id: i64, share: ShareCreate) ![]u8 {
    var path_buf: [64]u8 = undefined;
    const path = try std.fmt.bufPrint(&path_buf, "/projects/{}/shares", .{project_id});
    const body = try std.json.Stringify.valueAlloc(arena, share, .{});
    return client.put(arena, path, body);
}

/// Delete a share by hash string
pub fn deleteShare(arena: std.mem.Allocator, client: *Client, project_id: i64, hash: []const u8) !void {
    const path = try std.fmt.allocPrint(arena, "/projects/{}/shares/{s}", .{ project_id, hash });
    try client.delete(arena, path);
}

/// Get the current authenticated user — returns raw JSON body
pub fn getCurrentUser(arena: std.mem.Allocator, client: *Client) ![]u8 {
    return client.get(arena, "/user");
}

// ============================================================================
// MCP Tool Definitions
// ============================================================================

pub const tools = [_]mcp.Server.Tool{
    .{
        .name = "vikunja_list_webhooks",
        .description = "List webhooks for a project",
        .input_schema =
        \\{"type":"object","properties":{"project_id":{"type":"integer"}},"required":["project_id"]}
        ,
        .handler = handleListWebhooks,
    },
    .{
        .name = "vikunja_manage_webhook",
        .description = "Manage project webhooks: create, update events, or delete a webhook",
        .input_schema =
        \\{"type":"object","properties":{"action":{"type":"string","enum":["create","update","delete"]},"project_id":{"type":"integer"},"webhook_id":{"type":"integer"},"target_url":{"type":"string"},"events":{"type":"array","items":{"type":"string"},"description":"e.g. [\"task.created\",\"task.updated\"]"}},"required":["action","project_id"]}
        ,
        .handler = handleManageWebhook,
    },
    .{
        .name = "vikunja_list_webhook_events",
        .description = "List the available webhook event types (e.g. 'task.created', 'task.updated', 'project.deleted')",
        .input_schema = "{}",
        .handler = handleListWebhookEvents,
    },
    .{
        .name = "vikunja_list_shares",
        .description = "List share links for a project",
        .input_schema =
        \\{"type":"object","properties":{"project_id":{"type":"integer"}},"required":["project_id"]}
        ,
        .handler = handleListShares,
    },
    .{
        .name = "vikunja_create_share",
        .description = "Create a share link for a project",
        .input_schema =
        \\{"type":"object","properties":{"project_id":{"type":"integer"},"right":{"type":"integer","enum":[0,1,2],"description":"0=read,1=write,2=admin"}},"required":["project_id"]}
        ,
        .handler = handleCreateShare,
    },
    .{
        .name = "vikunja_delete_share",
        .description = "Delete a share link by its hash",
        .input_schema =
        \\{"type":"object","properties":{"project_id":{"type":"integer"},"hash":{"type":"string"}},"required":["project_id","hash"]}
        ,
        .handler = handleDeleteShare,
    },
    .{
        .name = "vikunja_get_current_user",
        .description = "Get the current authenticated Vikunja user (id, username, email)",
        .input_schema = "{}",
        .handler = handleGetCurrentUser,
    },
};

// ============================================================================
// Handlers
// ============================================================================

fn handleListWebhooks(arena: std.mem.Allocator, client: *Client, params: json.Value) ![]const u8 {
    const project_id = intParam(params, "project_id") orelse return error.MissingParam;
    return listWebhooks(arena, client, project_id);
}

fn handleManageWebhook(arena: std.mem.Allocator, client: *Client, params: json.Value) ![]const u8 {
    const action = strParam(params, "action") orelse return error.MissingParam;
    const project_id = intParam(params, "project_id") orelse return error.MissingParam;

    if (std.mem.eql(u8, action, "create")) {
        const target_url = strParam(params, "target_url") orelse return error.MissingParam;
        const events = try params_mod.stringArrayParam(arena, params, "events");
        const req: WebhookCreate = .{
            .target_url = target_url,
            .events = events,
        };
        return createWebhook(arena, client, project_id, req);
    } else if (std.mem.eql(u8, action, "update")) {
        const webhook_id = intParam(params, "webhook_id") orelse return error.MissingParam;
        const events = (try params_mod.stringArrayParam(arena, params, "events")) orelse return error.MissingParam;
        return updateWebhook(arena, client, project_id, webhook_id, events);
    } else if (std.mem.eql(u8, action, "delete")) {
        const webhook_id = intParam(params, "webhook_id") orelse return error.MissingParam;
        try deleteWebhook(arena, client, project_id, webhook_id);
        return arena.dupe(u8, "true");
    }
    return error.InvalidParam;
}

fn handleListWebhookEvents(arena: std.mem.Allocator, client: *Client, params: json.Value) ![]const u8 {
    _ = params;
    return listWebhookEvents(arena, client);
}

fn handleListShares(arena: std.mem.Allocator, client: *Client, params: json.Value) ![]const u8 {
    const project_id = intParam(params, "project_id") orelse return error.MissingParam;
    return listShares(arena, client, project_id);
}

fn handleCreateShare(arena: std.mem.Allocator, client: *Client, params: json.Value) ![]const u8 {
    const project_id = intParam(params, "project_id") orelse return error.MissingParam;
    const right = intParam(params, "right") orelse 0;
    const req: ShareCreate = .{ .right = right };
    return createShare(arena, client, project_id, req);
}

fn handleDeleteShare(arena: std.mem.Allocator, client: *Client, params: json.Value) ![]const u8 {
    const project_id = intParam(params, "project_id") orelse return error.MissingParam;
    const hash = strParam(params, "hash") orelse return error.MissingParam;
    try deleteShare(arena, client, project_id, hash);
    return arena.dupe(u8, "true");
}

fn handleGetCurrentUser(arena: std.mem.Allocator, client: *Client, params: json.Value) ![]const u8 {
    _ = params;
    return getCurrentUser(arena, client);
}

// ============================================================================
// Tests
// ============================================================================

test "WebhookCreate serializes correctly" {
    const allocator = std.testing.allocator;
    const webhook: WebhookCreate = .{
        .target_url = "https://example.com/webhook",
    };

    const json_str = try std.json.Stringify.valueAlloc(allocator, webhook, .{});
    defer allocator.free(json_str);

    try std.testing.expect(std.mem.indexOf(u8, json_str, "example.com") != null);
}

test "ShareCreate defaults to read right" {
    const allocator = std.testing.allocator;
    const share: ShareCreate = .{};
    const json_str = try std.json.Stringify.valueAlloc(allocator, share, .{});
    defer allocator.free(json_str);
    try std.testing.expect(std.mem.indexOf(u8, json_str, "\"right\":0") != null);
}
