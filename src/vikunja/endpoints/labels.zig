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

/// Label entity
pub const Label = struct {
    id: i64,
    title: []const u8,
    description: ?[]const u8,
    hex_color: ?[]const u8,
    created_by: ?User,
    created: ?[]const u8,
    updated: ?[]const u8,
};

/// Create label request
pub const LabelCreate = struct {
    title: []const u8,
    description: ?[]const u8 = null,
    hex_color: ?[]const u8 = null,
};

/// Update label request
pub const LabelUpdate = struct {
    title: ?[]const u8 = null,
    description: ?[]const u8 = null,
    hex_color: ?[]const u8 = null,
};

/// User reference
pub const User = struct {
    id: i64,
    username: ?[]const u8,
    name: ?[]const u8,
};

/// Saved filter entity
pub const Filter = struct {
    id: i64,
    title: []const u8,
    description: ?[]const u8,
    filters: ?FilterQuery,
    is_favorite: bool,
    owner: ?User,
    created: ?[]const u8,
    updated: ?[]const u8,
};

/// Filter query parameters
pub const FilterQuery = struct {
    sort_by: ?[][]const u8,
    order_by: ?[][]const u8,
    filter: ?[]const u8,
    filter_include_nulls: ?bool,
    s: ?[]const u8,
};

/// Create filter request
pub const FilterCreate = struct {
    title: []const u8,
    description: ?[]const u8 = null,
    filters: ?FilterQuery = null,
};

// ============================================================================
// API Functions — all return arena-owned []u8 (raw JSON body).
// ============================================================================

/// List all labels — returns raw JSON body
pub fn listLabels(arena: std.mem.Allocator, client: *Client) ![]u8 {
    return client.get(arena, "/labels");
}

/// Get a label by ID — returns raw JSON body
pub fn getLabel(arena: std.mem.Allocator, client: *Client, id: i64) ![]u8 {
    var path_buf: [64]u8 = undefined;
    const path = try std.fmt.bufPrint(&path_buf, "/labels/{}", .{id});
    return client.get(arena, path);
}

/// Create a label — returns raw JSON body
pub fn createLabel(arena: std.mem.Allocator, client: *Client, label: LabelCreate) ![]u8 {
    const body = try std.json.Stringify.valueAlloc(arena, label, .{});
    return client.put(arena, "/labels", body);
}

/// Update a label — returns raw JSON body
pub fn updateLabel(arena: std.mem.Allocator, client: *Client, id: i64, update: LabelUpdate) ![]u8 {
    var path_buf: [64]u8 = undefined;
    const path = try std.fmt.bufPrint(&path_buf, "/labels/{}", .{id});
    const body = try std.json.Stringify.valueAlloc(arena, update, .{});
    return client.post(arena, path, body);
}

/// Delete a label
pub fn deleteLabel(arena: std.mem.Allocator, client: *Client, id: i64) !void {
    var path_buf: [64]u8 = undefined;
    const path = try std.fmt.bufPrint(&path_buf, "/labels/{}", .{id});
    try client.delete(arena, path);
}

/// Add label to task — returns raw JSON body
pub fn addLabelToTask(arena: std.mem.Allocator, client: *Client, task_id: i64, label_id: i64) ![]u8 {
    var path_buf: [64]u8 = undefined;
    const path = try std.fmt.bufPrint(&path_buf, "/tasks/{}/labels", .{task_id});
    const LabelRef = struct { label_id: i64 };
    const body = try std.json.Stringify.valueAlloc(arena, LabelRef{ .label_id = label_id }, .{});
    return client.put(arena, path, body);
}

/// Remove label from task
pub fn removeLabelFromTask(arena: std.mem.Allocator, client: *Client, task_id: i64, label_id: i64) !void {
    var path_buf: [128]u8 = undefined;
    const path = try std.fmt.bufPrint(&path_buf, "/tasks/{}/labels/{}", .{ task_id, label_id });
    try client.delete(arena, path);
}

// ============================================================================
// API Functions - Filters
// ============================================================================

/// Create a saved filter — returns raw JSON body
pub fn createFilter(arena: std.mem.Allocator, client: *Client, filter: FilterCreate) ![]u8 {
    const body = try std.json.Stringify.valueAlloc(arena, filter, .{});
    return client.put(arena, "/filters", body);
}

/// List saved filters. Prefer the direct endpoint, but fall back to documented
/// pseudo-project discovery for instances where the collection route is blocked.
pub fn listFilters(arena: std.mem.Allocator, client: *Client) ![]u8 {
    return client.get(arena, "/filters") catch |err| switch (err) {
        error.MethodNotAllowed, error.Forbidden => listFiltersFromPseudoProjects(arena, client),
        else => err,
    };
}

/// Get a saved filter by ID — returns raw JSON body
pub fn getFilter(arena: std.mem.Allocator, client: *Client, id: i64) ![]u8 {
    var path_buf: [64]u8 = undefined;
    const path = try std.fmt.bufPrint(&path_buf, "/filters/{}", .{id});
    return client.get(arena, path) catch |err| switch (err) {
        error.NotFound, error.MethodNotAllowed, error.Forbidden => getFilterFromPseudoProject(arena, client, id),
        else => err,
    };
}

fn listFiltersFromPseudoProjects(arena: std.mem.Allocator, client: *Client) ![]u8 {
    const projects_body = try client.get(arena, "/projects");
    const parsed = try std.json.parseFromSlice(json.Value, arena, projects_body, .{});
    if (parsed.value != .array) return error.InvalidResponse;

    var filters: std.ArrayList(u8) = .empty;
    var aw: std.Io.Writer.Allocating = .fromArrayList(arena, &filters);
    const w = &aw.writer;
    try w.writeByte('[');

    var wrote_any = false;
    for (parsed.value.array.items) |project| {
        if (project != .object) continue;
        const project_id = project.object.get("id") orelse continue;
        if (project_id != .integer or project_id.integer >= 0) continue;

        if (wrote_any) try w.writeByte(',');
        wrote_any = true;

        const title = switch (project.object.get("title") orelse .null) {
            .string => |s| s,
            else => "",
        };
        const description = switch (project.object.get("description") orelse .null) {
            .string => |s| s,
            else => "",
        };

        try w.print(
            "{{\"id\":{},\"title\":{s},\"description\":{s},\"filters\":null}}",
            .{
                -project_id.integer,
                try std.json.Stringify.valueAlloc(arena, title, .{}),
                try std.json.Stringify.valueAlloc(arena, description, .{}),
            },
        );
    }

    try w.writeByte(']');
    return aw.toOwnedSlice();
}

fn getFilterFromPseudoProject(arena: std.mem.Allocator, client: *Client, id: i64) ![]u8 {
    const projects_body = try client.get(arena, "/projects");
    const parsed = try std.json.parseFromSlice(json.Value, arena, projects_body, .{});
    if (parsed.value != .array) return error.InvalidResponse;

    for (parsed.value.array.items) |project| {
        if (project != .object) continue;
        const project_id = project.object.get("id") orelse continue;
        if (project_id != .integer) continue;
        if (project_id.integer != -id) continue;

        const title = switch (project.object.get("title") orelse .null) {
            .string => |s| s,
            else => "",
        };
        const description = switch (project.object.get("description") orelse .null) {
            .string => |s| s,
            else => "",
        };

        return std.fmt.allocPrint(arena,
            "{{\"id\":{},\"title\":{s},\"description\":{s},\"filters\":null}}",
            .{
                id,
                try std.json.Stringify.valueAlloc(arena, title, .{}),
                try std.json.Stringify.valueAlloc(arena, description, .{}),
            },
        );
    }

    return error.FilterNotFound;
}

/// Delete a saved filter
pub fn deleteFilter(arena: std.mem.Allocator, client: *Client, id: i64) !void {
    var path_buf: [64]u8 = undefined;
    const path = try std.fmt.bufPrint(&path_buf, "/filters/{}", .{id});
    try client.delete(arena, path);
}

// ============================================================================
// MCP Tool Definitions
// ============================================================================

pub const tools = [_]mcp.Server.Tool{
    .{
        .name = "vikunja_list_labels",
        .description = "List all labels",
        .input_schema = "{}",
        .handler = handleListLabels,
    },
    .{
        .name = "vikunja_get_label",
        .description = "Get a single label by ID",
        .input_schema =
        \\{"type":"object","properties":{"id":{"type":"integer"}},"required":["id"]}
        ,
        .handler = handleGetLabel,
    },
    .{
        .name = "vikunja_create_label",
        .description = "Create a new label",
        .input_schema =
        \\{"type":"object","properties":{"title":{"type":"string"},"description":{"type":"string"},"hex_color":{"type":"string","description":"Hex color e.g. #ff0000"}},"required":["title"]}
        ,
        .handler = handleCreateLabel,
    },
    .{
        .name = "vikunja_update_label",
        .description = "Update an existing label. Only the supplied fields will be changed.",
        .input_schema =
        \\{"type":"object","properties":{"id":{"type":"integer"},"title":{"type":"string"},"description":{"type":"string"},"hex_color":{"type":"string","description":"Hex color e.g. #ff0000"}},"required":["id"]}
        ,
        .handler = handleUpdateLabel,
    },
    .{
        .name = "vikunja_delete_label",
        .description = "Delete a label",
        .input_schema =
        \\{"type":"object","properties":{"id":{"type":"integer"}},"required":["id"]}
        ,
        .handler = handleDeleteLabel,
    },
    .{
        .name = "vikunja_add_label_to_task",
        .description = "Add a label to a task",
        .input_schema =
        \\{"type":"object","properties":{"task_id":{"type":"integer"},"label_id":{"type":"integer"}},"required":["task_id","label_id"]}
        ,
        .handler = handleAddLabelToTask,
    },
    .{
        .name = "vikunja_remove_label_from_task",
        .description = "Remove a label from a task",
        .input_schema =
        \\{"type":"object","properties":{"task_id":{"type":"integer"},"label_id":{"type":"integer"}},"required":["task_id","label_id"]}
        ,
        .handler = handleRemoveLabelFromTask,
    },
    .{
        .name = "vikunja_list_filters",
        .description = "List saved filters. Falls back to saved-filter pseudo-project discovery when needed.",
        .input_schema = "{}",
        .handler = handleListFilters,
    },
    .{
        .name = "vikunja_get_filter",
        .description = "Get a saved filter by ID",
        .input_schema =
        \\{"type":"object","properties":{"id":{"type":"integer"}},"required":["id"]}
        ,
        .handler = handleGetFilter,
    },
    .{
        .name = "vikunja_create_filter",
        .description = "Create a saved filter. The filters object can include sort_by/order_by (arrays of field names), filter (Vikunja filter expression), filter_include_nulls, and s (search).",
        .input_schema =
        \\{"type":"object","properties":{"title":{"type":"string"},"description":{"type":"string"},"filters":{"type":"object","description":"{\"sort_by\":[\"priority\"],\"order_by\":[\"desc\"],\"filter\":\"done = false\", \"filter_include_nulls\":true, \"s\":\"search term\"}"}},"required":["title"]}
        ,
        .handler = handleCreateFilter,
    },
    .{
        .name = "vikunja_delete_filter",
        .description = "Delete a saved filter",
        .input_schema =
        \\{"type":"object","properties":{"id":{"type":"integer"}},"required":["id"]}
        ,
        .handler = handleDeleteFilter,
    },
};

// ============================================================================
// Handlers
// ============================================================================

fn handleListLabels(arena: std.mem.Allocator, client: *Client, params: json.Value) ![]const u8 {
    _ = params;
    return listLabels(arena, client);
}

fn handleGetLabel(arena: std.mem.Allocator, client: *Client, params: json.Value) ![]const u8 {
    const id = intParam(params, "id") orelse return error.MissingParam;
    return getLabel(arena, client, id);
}

fn handleUpdateLabel(arena: std.mem.Allocator, client: *Client, params: json.Value) ![]const u8 {
    const id = intParam(params, "id") orelse return error.MissingParam;
    const req: LabelUpdate = .{
        .title = strParam(params, "title"),
        .description = strParam(params, "description"),
        .hex_color = strParam(params, "hex_color"),
    };
    return updateLabel(arena, client, id, req);
}

fn handleCreateFilter(arena: std.mem.Allocator, client: *Client, params: json.Value) ![]const u8 {
    const title = strParam(params, "title") orelse return error.MissingParam;

    // The `filters` field can be an object (LLM-friendly) or a JSON string
    // (the underlying API uses an object directly, but LLMs sometimes stringify).
    var fq: ?FilterQuery = null;
    if (params.object.get("filters")) |raw| {
        fq = switch (raw) {
            .string => |s| blk: {
                const parsed = try std.json.parseFromSlice(json.Value, arena, s, .{});
                break :blk filterQueryFromValue(arena, parsed.value);
            },
            .object => filterQueryFromValue(arena, raw),
            else => null,
        };
    }

    const req: FilterCreate = .{
        .title = title,
        .description = strParam(params, "description"),
        .filters = fq,
    };
    return createFilter(arena, client, req);
}

fn filterQueryFromValue(arena: std.mem.Allocator, val: json.Value) ?FilterQuery {
    if (val != .object) return null;
    const o = val.object;

    // sort_by / order_by: arrays of strings
    var sort_by: ?[][]const u8 = null;
    var order_by: ?[][]const u8 = null;
    if (o.get("sort_by")) |v| {
        if (v == .array) {
            var list: std.ArrayList([]const u8) = .empty;
            for (v.array.items) |item| {
                if (item == .string) list.append(arena, item.string) catch return null;
            }
            if (list.items.len > 0) sort_by = list.toOwnedSlice(arena) catch null;
        }
    }
    if (o.get("order_by")) |v| {
        if (v == .array) {
            var list: std.ArrayList([]const u8) = .empty;
            for (v.array.items) |item| {
                if (item == .string) list.append(arena, item.string) catch return null;
            }
            if (list.items.len > 0) order_by = list.toOwnedSlice(arena) catch null;
        }
    }

    return .{
        .sort_by = sort_by,
        .order_by = order_by,
        .filter = if (o.get("filter")) |v| if (v == .string) v.string else null else null,
        .filter_include_nulls = blk: {
            if (o.get("filter_include_nulls")) |v| {
                if (v == .bool) break :blk @as(?bool, v.bool);
            }
            break :blk @as(?bool, null);
        },
        .s = if (o.get("s")) |v| if (v == .string) v.string else null else null,
    };
}

fn handleCreateLabel(arena: std.mem.Allocator, client: *Client, params: json.Value) ![]const u8 {
    const title = strParam(params, "title") orelse return error.MissingParam;
    const req: LabelCreate = .{
        .title = title,
        .hex_color = strParam(params, "hex_color"),
        .description = strParam(params, "description"),
    };
    return createLabel(arena, client, req);
}

fn handleDeleteLabel(arena: std.mem.Allocator, client: *Client, params: json.Value) ![]const u8 {
    const id = intParam(params, "id") orelse return error.MissingParam;
    try deleteLabel(arena, client, id);
    return arena.dupe(u8, "true");
}

fn handleAddLabelToTask(arena: std.mem.Allocator, client: *Client, params: json.Value) ![]const u8 {
    const task_id = intParam(params, "task_id") orelse return error.MissingParam;
    const label_id = intParam(params, "label_id") orelse return error.MissingParam;
    return addLabelToTask(arena, client, task_id, label_id);
}

fn handleGetFilter(arena: std.mem.Allocator, client: *Client, params: json.Value) ![]const u8 {
    const id = intParam(params, "id") orelse return error.MissingParam;
    return getFilter(arena, client, id);
}

fn handleListFilters(arena: std.mem.Allocator, client: *Client, params: json.Value) ![]const u8 {
    _ = params;
    return listFilters(arena, client);
}

fn handleRemoveLabelFromTask(arena: std.mem.Allocator, client: *Client, params: json.Value) ![]const u8 {
    const task_id = intParam(params, "task_id") orelse return error.MissingParam;
    const label_id = intParam(params, "label_id") orelse return error.MissingParam;
    try removeLabelFromTask(arena, client, task_id, label_id);
    return arena.dupe(u8, "true");
}

fn handleDeleteFilter(arena: std.mem.Allocator, client: *Client, params: json.Value) ![]const u8 {
    const id = intParam(params, "id") orelse return error.MissingParam;
    try deleteFilter(arena, client, id);
    return arena.dupe(u8, "true");
}

// ============================================================================
// Tests
// ============================================================================

test "LabelCreate serializes correctly" {
    const allocator = std.testing.allocator;
    const label: LabelCreate = .{
        .title = "bug",
        .hex_color = "#ff0000",
    };

    const json_str = try std.json.Stringify.valueAlloc(allocator, label, .{});
    defer allocator.free(json_str);

    try std.testing.expect(std.mem.indexOf(u8, json_str, "bug") != null);
    try std.testing.expect(std.mem.indexOf(u8, json_str, "#ff0000") != null);
}
