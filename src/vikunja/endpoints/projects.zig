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

/// Project entity
pub const Project = struct {
    id: i64,
    title: []const u8,
    description: ?[]const u8,
    hex_color: ?[]const u8,
    parent_project_id: ?i64,
    is_archived: bool,
    is_favorited: bool,
    position: f64,

    // Relations
    views: ?[]View,
    owner: ?User,

    // Timestamps
    created: ?[]const u8,
    updated: ?[]const u8,
};

/// Create project request
pub const ProjectCreate = struct {
    title: []const u8,
    description: ?[]const u8 = null,
    hex_color: ?[]const u8 = null,
    parent_project_id: ?i64 = null,
};

/// Update project request
pub const ProjectUpdate = struct {
    title: ?[]const u8 = null,
    description: ?[]const u8 = null,
    hex_color: ?[]const u8 = null,
    is_archived: ?bool = null,
    is_favorited: ?bool = null,
    position: ?f64 = null,
};

/// Project view (list, kanban, gantt, table)
pub const View = struct {
    id: i64,
    title: []const u8,
    description: ?[]const u8,
    view_kind: ViewKind,
    position: f64,
    filter: ?[]const u8,
    default_bucket_id: ?i64,
    done_bucket_id: ?i64,
};

/// View kind — stored as integer in JSON, displayed as string to MCP.
pub const ViewKind = enum(i32) {
    list = 0,
    kanban = 1,
    gantt = 2,
    table = 3,
};

pub fn viewKindFromString(s: []const u8) !ViewKind {
    if (std.mem.eql(u8, s, "list")) return .list;
    if (std.mem.eql(u8, s, "kanban")) return .kanban;
    if (std.mem.eql(u8, s, "gantt")) return .gantt;
    if (std.mem.eql(u8, s, "table")) return .table;
    return error.UnknownViewKind;
}

/// Create view request
pub const ViewCreate = struct {
    title: []const u8,
    view_kind: ViewKind,
    description: ?[]const u8 = null,
};

/// Update view request
pub const ViewUpdate = struct {
    title: ?[]const u8 = null,
    description: ?[]const u8 = null,
    view_kind: ?ViewKind = null,
    filter: ?[]const u8 = null,
    position: ?f64 = null,
};

/// Kanban bucket
pub const Bucket = struct {
    id: i64,
    title: []const u8,
    position: f64,
    project_view_id: i64,
    limit: ?i64,
    is_done_bucket: bool,
};

/// Create bucket request
pub const BucketCreate = struct {
    title: []const u8,
    position: ?f64 = null,
    limit: ?i64 = null,
};

/// Update bucket request
pub const BucketUpdate = struct {
    title: ?[]const u8 = null,
    position: ?f64 = null,
    limit: ?i64 = null,
};

/// User reference
pub const User = struct {
    id: i64,
    username: []const u8,
    name: ?[]const u8,
    email: ?[]const u8,
    created: ?[]const u8,
    updated: ?[]const u8,
};

/// Team reference
pub const Team = struct {
    id: i64,
    name: []const u8,
    description: ?[]const u8,
};

/// Project share (link share)
pub const ProjectShare = struct {
    id: i64,
    project_id: i64,
    hash: []const u8,
    right: i64,
    sharing_type: ?i64,
    created: ?[]const u8,
    updated: ?[]const u8,
};

/// Create share request — right: 0=read, 1=write, 2=admin
pub const ProjectShareCreate = struct {
    right: i64 = 0,
};

// ============================================================================
// API Functions — helpers return raw JSON body (arena-owned).
// The UAF pattern (defer parsed.deinit(); return parsed.value) is avoided:
// callers use an arena allocator and return the raw body string directly,
// or re-stringify after parsing within the arena.
// ============================================================================

/// List all projects — returns raw JSON body
pub fn listProjects(arena: std.mem.Allocator, client: *Client) ![]u8 {
    return client.get(arena, "/projects");
}

/// Get a single project by ID — returns raw JSON body
pub fn getProject(arena: std.mem.Allocator, client: *Client, id: i64) ![]u8 {
    var path_buf: [64]u8 = undefined;
    const path = try std.fmt.bufPrint(&path_buf, "/projects/{}", .{id});
    return client.get(arena, path);
}

/// Create a new project — returns raw JSON body
pub fn createProject(arena: std.mem.Allocator, client: *Client, project: ProjectCreate) ![]u8 {
    const body = try std.json.Stringify.valueAlloc(arena, project, .{});
    return client.put(arena, "/projects", body);
}

/// Update an existing project — returns raw JSON body
pub fn updateProject(arena: std.mem.Allocator, client: *Client, id: i64, update: ProjectUpdate) ![]u8 {
    var path_buf: [64]u8 = undefined;
    const path = try std.fmt.bufPrint(&path_buf, "/projects/{}", .{id});
    const body = try std.json.Stringify.valueAlloc(arena, update, .{});
    return client.post(arena, path, body);
}

/// Delete a project
pub fn deleteProject(arena: std.mem.Allocator, client: *Client, id: i64) !void {
    var path_buf: [64]u8 = undefined;
    const path = try std.fmt.bufPrint(&path_buf, "/projects/{}", .{id});
    try client.delete(arena, path);
}

/// Duplicate a project — returns raw JSON body
pub fn duplicateProject(arena: std.mem.Allocator, client: *Client, id: i64) ![]u8 {
    var path_buf: [64]u8 = undefined;
    const path = try std.fmt.bufPrint(&path_buf, "/projects/{}/duplicate", .{id});
    return client.put(arena, path, "{}");
}

// ============================================================================
// Views API
// ============================================================================

/// List all views for a project — returns raw JSON body
pub fn listViews(arena: std.mem.Allocator, client: *Client, project_id: i64) ![]u8 {
    var path_buf: [64]u8 = undefined;
    const path = try std.fmt.bufPrint(&path_buf, "/projects/{}/views", .{project_id});
    return client.get(arena, path);
}

/// Get a single view — returns raw JSON body
pub fn getView(arena: std.mem.Allocator, client: *Client, project_id: i64, view_id: i64) ![]u8 {
    var path_buf: [128]u8 = undefined;
    const path = try std.fmt.bufPrint(&path_buf, "/projects/{}/views/{}", .{ project_id, view_id });
    return client.get(arena, path);
}

/// Create a view — returns raw JSON body
pub fn createView(arena: std.mem.Allocator, client: *Client, project_id: i64, view: ViewCreate) ![]u8 {
    var path_buf: [64]u8 = undefined;
    const path = try std.fmt.bufPrint(&path_buf, "/projects/{}/views", .{project_id});
    const body = try std.json.Stringify.valueAlloc(arena, view, .{});
    return client.put(arena, path, body);
}

/// Delete a view
pub fn deleteView(arena: std.mem.Allocator, client: *Client, project_id: i64, view_id: i64) !void {
    var path_buf: [128]u8 = undefined;
    const path = try std.fmt.bufPrint(&path_buf, "/projects/{}/views/{}", .{ project_id, view_id });
    try client.delete(arena, path);
}

// ============================================================================
// Buckets API
// ============================================================================

/// List all buckets for a kanban view — returns raw JSON body
pub fn listBuckets(arena: std.mem.Allocator, client: *Client, project_id: i64, view_id: i64) ![]u8 {
    var path_buf: [128]u8 = undefined;
    const path = try std.fmt.bufPrint(&path_buf, "/projects/{}/views/{}/buckets", .{ project_id, view_id });
    return client.get(arena, path);
}

/// Create a bucket — returns raw JSON body
pub fn createBucket(arena: std.mem.Allocator, client: *Client, project_id: i64, view_id: i64, bucket: BucketCreate) ![]u8 {
    var path_buf: [128]u8 = undefined;
    const path = try std.fmt.bufPrint(&path_buf, "/projects/{}/views/{}/buckets", .{ project_id, view_id });
    const body = try std.json.Stringify.valueAlloc(arena, bucket, .{});
    return client.put(arena, path, body);
}

/// Delete a bucket
pub fn deleteBucket(arena: std.mem.Allocator, client: *Client, project_id: i64, view_id: i64, bucket_id: i64) !void {
    var path_buf: [192]u8 = undefined;
    const path = try std.fmt.bufPrint(&path_buf, "/projects/{}/views/{}/buckets/{}", .{ project_id, view_id, bucket_id });
    try client.delete(arena, path);
}

/// Update an existing bucket (e.g. rename, set limit) — returns raw JSON body.
/// POST /projects/{id}/views/{view}/buckets/{bucketID}
pub fn updateBucket(arena: std.mem.Allocator, client: *Client, project_id: i64, view_id: i64, bucket_id: i64, update: BucketUpdate) ![]u8 {
    var path_buf: [192]u8 = undefined;
    const path = try std.fmt.bufPrint(&path_buf, "/projects/{}/views/{}/buckets/{}", .{ project_id, view_id, bucket_id });
    const body = try std.json.Stringify.valueAlloc(arena, update, .{});
    return client.post(arena, path, body);
}

/// List tasks in a specific project view — returns raw JSON body.
/// GET /projects/{id}/views/{view}/tasks
pub fn listViewTasks(arena: std.mem.Allocator, client: *Client, project_id: i64, view_id: i64) ![]u8 {
    var path_buf: [128]u8 = undefined;
    const path = try std.fmt.bufPrint(&path_buf, "/projects/{}/views/{}/tasks", .{ project_id, view_id });
    return client.get(arena, path);
}

/// Update a project view (e.g. rename, change filter) — returns raw JSON body.
/// POST /projects/{project}/views/{id}
pub fn updateView(arena: std.mem.Allocator, client: *Client, project_id: i64, view_id: i64, update: ViewUpdate) ![]u8 {
    var path_buf: [128]u8 = undefined;
    const path = try std.fmt.bufPrint(&path_buf, "/projects/{}/views/{}", .{ project_id, view_id });
    const body = try std.json.Stringify.valueAlloc(arena, update, .{});
    return client.post(arena, path, body);
}

/// Describe a project's full structure: views, buckets, and per-bucket task counts.
///
/// Fetches the project, all its views, and — for kanban views — the bucket
/// distribution with per-bucket task counts in a single call. This is the
/// authoritative answer to "what's the state of this project?".
///
/// Output is a human-readable text summary, e.g.:
///
///   Project: Workstream Board (id=4)
///   Views:
///     - Kanban "Main Board" (id=6) — 13 tasks across 3 buckets
///       • To-Do (bucket 12): 3 tasks
///       • Doing (bucket 13): 2 tasks
///       • Done  (bucket 14): 8 tasks
///     - Table "All Tasks" (id=7) — 104 tasks (flat list)
pub fn describeProject(arena: std.mem.Allocator, client: *Client, project_id: i64) ![]u8 {
    const project_body = try getProject(arena, client, project_id);
    const project = try std.json.parseFromSlice(json.Value, arena, project_body, .{});
    if (project.value != .object) return error.InvalidResponse;

    const project_title = switch (project.value.object.get("title") orelse .null) {
        .string => |s| s,
        else => "(untitled)",
    };

    const views_body = try listViews(arena, client, project_id);
    const views_parsed = try std.json.parseFromSlice(json.Value, arena, views_body, .{});
    if (views_parsed.value != .array) return error.InvalidResponse;

    var out: std.ArrayList(u8) = .empty;
    var aw: std.Io.Writer.Allocating = .fromArrayList(arena, &out);
    const w = &aw.writer;

    try w.print("Project: {s} (id={})\n", .{ project_title, project_id });
    try w.print("Views: {}\n", .{views_parsed.value.array.items.len});

    for (views_parsed.value.array.items) |view| {
        if (view != .object) continue;
        const view_id: i64 = switch (view.object.get("id") orelse .null) {
            .integer => |i| @as(i64, i),
            .float => |f| @as(i64, @intFromFloat(f)),
            else => continue,
        };
        const view_title = switch (view.object.get("title") orelse .null) {
            .string => |s| s,
            else => "(untitled)",
        };
        const view_kind = switch (view.object.get("view_kind") orelse .null) {
            .string => |s| s,
            else => "list",
        };

        try w.print("  - {s} \"{s}\" (id={})\n", .{ view_kind, view_title, view_id });

        // For kanban views, fetch bucket distribution from the view endpoint
        if (std.mem.eql(u8, view_kind, "kanban")) {
            var path_buf: [128]u8 = undefined;
            const path = try std.fmt.bufPrint(&path_buf, "/projects/{}/views/{}/tasks", .{ project_id, view_id });
            const tasks_body = try client.get(arena, path);
            try formatKanbanBuckets(w, tasks_body);
        } else {
            // For non-kanban views, fetch the count via the count endpoint
            var path_buf: [64]u8 = undefined;
            const path = try std.fmt.bufPrint(&path_buf, "/tasks/all?project_id={}", .{project_id});
            const body = try client.get(arena, path);
            const count = countTasksInResponse(arena, body);
            try w.print("    {d} task{s} (flat list)\n", .{ count, if (count == 1) "" else "s" });
        }
    }

    return aw.toOwnedSlice();
}

/// Pure helper: format a kanban view's bucket distribution to a writer.
/// Extracts (id, title, task_count) from each bucket and writes bullet lines
/// plus a totals line. Used by describeProject and by tests.
pub fn formatKanbanBuckets(w: *std.Io.Writer, view_tasks_response: []const u8) !void {
    var arena = std.heap.ArenaAllocator.init(std.heap.page_allocator);
    defer arena.deinit();
    const aa = arena.allocator();

    const parsed = std.json.parseFromSlice(json.Value, aa, view_tasks_response, .{}) catch return;
    if (parsed.value != .array) return;

    var total_in_view: usize = 0;
    var bucket_count: usize = 0;
    for (parsed.value.array.items) |bucket| {
        if (bucket != .object) continue;
        bucket_count += 1;
        const bucket_id: i64 = switch (bucket.object.get("id") orelse .null) {
            .integer => |i| @as(i64, i),
            .float => |f| @as(i64, @intFromFloat(f)),
            else => continue,
        };
        const bucket_title = switch (bucket.object.get("title") orelse .null) {
            .string => |s| s,
            else => "(untitled)",
        };
        // Prefer the server-side `count` field; fall back to counting the tasks array.
        var task_count: usize = 0;
        if (bucket.object.get("count")) |c| {
            task_count = switch (c) {
                .integer => |i| @intCast(@as(i64, i)),
                .float => |f| @intCast(@as(i64, @intFromFloat(f))),
                else => 0,
            };
        }
        if (task_count == 0) {
            if (bucket.object.get("tasks")) |t| {
                if (t == .array) task_count = t.array.items.len;
            }
        }
        total_in_view += task_count;
        try w.print("      • {s} (bucket {d}): {d} task{s}\n", .{
            bucket_title,
            bucket_id,
            task_count,
            if (task_count == 1) "" else "s",
        });
    }
    try w.print("    Total: {d} task{s} in {d} bucket{s}\n", .{
        total_in_view,
        if (total_in_view == 1) "" else "s",
        bucket_count,
        if (bucket_count == 1) "" else "s",
    });
}

/// Count tasks in a paginated /tasks response body.
/// This counts items in the response array. For accurate totals beyond the
/// server's per_page, use vikunja_count_tasks explicitly.
pub fn countTasksInResponse(arena: std.mem.Allocator, body: []const u8) usize {
    const parsed = std.json.parseFromSlice(json.Value, arena, body, .{}) catch return 0;
    if (parsed.value != .array) return 0;
    return parsed.value.array.items.len;
}

// ============================================================================
// Shares API
// ============================================================================

/// List all shares for a project — returns raw JSON body
pub fn listShares(arena: std.mem.Allocator, client: *Client, project_id: i64) ![]u8 {
    var path_buf: [64]u8 = undefined;
    const path = try std.fmt.bufPrint(&path_buf, "/projects/{}/shares", .{project_id});
    return client.get(arena, path);
}

/// Create a share link — returns raw JSON body
pub fn createShare(arena: std.mem.Allocator, client: *Client, project_id: i64, share: ProjectShareCreate) ![]u8 {
    var path_buf: [64]u8 = undefined;
    const path = try std.fmt.bufPrint(&path_buf, "/projects/{}/shares", .{project_id});
    const body = try std.json.Stringify.valueAlloc(arena, share, .{});
    return client.put(arena, path, body);
}

/// Delete a share (hash string)
pub fn deleteShare(arena: std.mem.Allocator, client: *Client, project_id: i64, hash: []const u8) !void {
    const path = try std.fmt.allocPrint(arena, "/projects/{}/shares/{s}", .{ project_id, hash });
    try client.delete(arena, path);
}

// ============================================================================
// Project <-> User membership
// ============================================================================

/// User permission on a project — wraps the ProjectUser model.
pub const ProjectUserPermission = struct {
    username: []const u8,
    /// 0=read, 1=write, 2=admin
    permission: i64 = 0,
};

/// List users with access to a project — returns raw JSON body.
/// GET /projects/{id}/projectusers
pub fn listProjectUsers(arena: std.mem.Allocator, client: *Client, project_id: i64) ![]u8 {
    var path_buf: [64]u8 = undefined;
    const path = try std.fmt.bufPrint(&path_buf, "/projects/{}/projectusers", .{project_id});
    return client.get(arena, path);
}

/// Add a user to a project (PUT /projects/{id}/users).
pub fn addProjectUser(arena: std.mem.Allocator, client: *Client, project_id: i64, perm: ProjectUserPermission) ![]u8 {
    var path_buf: [64]u8 = undefined;
    const path = try std.fmt.bufPrint(&path_buf, "/projects/{}/users", .{project_id});
    const body = try std.json.Stringify.valueAlloc(arena, perm, .{});
    return client.put(arena, path, body);
}

/// Update a user's permission on a project (POST /projects/{projectID}/users/{userID}).
pub fn updateProjectUser(arena: std.mem.Allocator, client: *Client, project_id: i64, user_id: i64, perm: ProjectUserPermission) ![]u8 {
    var path_buf: [128]u8 = undefined;
    const path = try std.fmt.bufPrint(&path_buf, "/projects/{}/users/{}", .{ project_id, user_id });
    const body = try std.json.Stringify.valueAlloc(arena, perm, .{});
    return client.post(arena, path, body);
}

/// Remove a user from a project (DELETE /projects/{projectID}/users/{userID}).
pub fn removeProjectUser(arena: std.mem.Allocator, client: *Client, project_id: i64, user_id: i64) !void {
    var path_buf: [128]u8 = undefined;
    const path = try std.fmt.bufPrint(&path_buf, "/projects/{}/users/{}", .{ project_id, user_id });
    try client.delete(arena, path);
}

// ============================================================================
// Project <-> Team membership
// ============================================================================

/// Team permission on a project.
pub const ProjectTeamPermission = struct {
    team_id: i64,
    /// 0=read, 1=write, 2=admin
    permission: i64 = 0,
};

/// List teams with access to a project — returns raw JSON body.
pub fn listProjectTeams(arena: std.mem.Allocator, client: *Client, project_id: i64) ![]u8 {
    var path_buf: [64]u8 = undefined;
    const path = try std.fmt.bufPrint(&path_buf, "/projects/{}/teams", .{project_id});
    return client.get(arena, path);
}

/// Add a team to a project (PUT /projects/{id}/teams).
pub fn addProjectTeam(arena: std.mem.Allocator, client: *Client, project_id: i64, perm: ProjectTeamPermission) ![]u8 {
    var path_buf: [64]u8 = undefined;
    const path = try std.fmt.bufPrint(&path_buf, "/projects/{}/teams", .{project_id});
    const body = try std.json.Stringify.valueAlloc(arena, perm, .{});
    return client.put(arena, path, body);
}

/// Update a team's permission on a project (POST /projects/{projectID}/teams/{teamID}).
pub fn updateProjectTeam(arena: std.mem.Allocator, client: *Client, project_id: i64, team_id: i64, perm: ProjectTeamPermission) ![]u8 {
    var path_buf: [128]u8 = undefined;
    const path = try std.fmt.bufPrint(&path_buf, "/projects/{}/teams/{}", .{ project_id, team_id });
    const body = try std.json.Stringify.valueAlloc(arena, perm, .{});
    return client.post(arena, path, body);
}

/// Remove a team from a project (DELETE /projects/{projectID}/teams/{teamID}).
pub fn removeProjectTeam(arena: std.mem.Allocator, client: *Client, project_id: i64, team_id: i64) !void {
    var path_buf: [128]u8 = undefined;
    const path = try std.fmt.bufPrint(&path_buf, "/projects/{}/teams/{}", .{ project_id, team_id });
    try client.delete(arena, path);
}

// ============================================================================
// MCP Tool Definitions
// ============================================================================

pub const tools = [_]mcp.Server.Tool{
    .{
        .name = "vikunja_list_projects",
        .description = "List all projects the user has access to",
        .input_schema = "{}",
        .handler = handleListProjects,
    },
    .{
        .name = "vikunja_get_project",
        .description = "Get details of a specific project",
        .input_schema =
        \\{"type":"object","properties":{"id":{"type":"integer"}},"required":["id"]}
        ,
        .handler = handleGetProject,
    },
    .{
        .name = "vikunja_create_project",
        .description = "Create a new project",
        .input_schema =
        \\{"type":"object","properties":{"title":{"type":"string"},"description":{"type":"string"},"parent_project_id":{"type":"integer"}},"required":["title"]}
        ,
        .handler = handleCreateProject,
    },
    .{
        .name = "vikunja_update_project",
        .description = "Update an existing project",
        .input_schema =
        \\{"type":"object","properties":{"id":{"type":"integer"},"title":{"type":"string"},"description":{"type":"string"},"is_archived":{"type":"boolean"}},"required":["id"]}
        ,
        .handler = handleUpdateProject,
    },
    .{
        .name = "vikunja_delete_project",
        .description = "Delete a project",
        .input_schema =
        \\{"type":"object","properties":{"id":{"type":"integer"}},"required":["id"]}
        ,
        .handler = handleDeleteProject,
    },
    .{
        .name = "vikunja_duplicate_project",
        .description = "Duplicate an existing project",
        .input_schema =
        \\{"type":"object","properties":{"id":{"type":"integer"}},"required":["id"]}
        ,
        .handler = handleDuplicateProject,
    },
    .{
        .name = "vikunja_list_views",
        .description = "List all views for a project",
        .input_schema =
        \\{"type":"object","properties":{"project_id":{"type":"integer"}},"required":["project_id"]}
        ,
        .handler = handleListViews,
    },
    .{
        .name = "vikunja_create_view",
        .description = "Create a new view (list/kanban/gantt/table) for a project",
        .input_schema =
        \\{"type":"object","properties":{"project_id":{"type":"integer"},"title":{"type":"string"},"view_kind":{"type":"string","enum":["list","kanban","gantt","table"]}},"required":["project_id","title","view_kind"]}
        ,
        .handler = handleCreateView,
    },
    .{
        .name = "vikunja_delete_view",
        .description = "Delete a view from a project",
        .input_schema =
        \\{"type":"object","properties":{"project_id":{"type":"integer"},"view_id":{"type":"integer"}},"required":["project_id","view_id"]}
        ,
        .handler = handleDeleteView,
    },
    .{
        .name = "vikunja_list_buckets",
        .description = "List all Kanban buckets for a view",
        .input_schema =
        \\{"type":"object","properties":{"project_id":{"type":"integer"},"view_id":{"type":"integer"}},"required":["project_id","view_id"]}
        ,
        .handler = handleListBuckets,
    },
    .{
        .name = "vikunja_create_bucket",
        .description = "Create a new Kanban bucket",
        .input_schema =
        \\{"type":"object","properties":{"project_id":{"type":"integer"},"view_id":{"type":"integer"},"title":{"type":"string"}},"required":["project_id","view_id","title"]}
        ,
        .handler = handleCreateBucket,
    },
    .{
        .name = "vikunja_delete_bucket",
        .description = "Delete a Kanban bucket",
        .input_schema =
        \\{"type":"object","properties":{"project_id":{"type":"integer"},"view_id":{"type":"integer"},"bucket_id":{"type":"integer"}},"required":["project_id","view_id","bucket_id"]}
        ,
        .handler = handleDeleteBucket,
    },
    .{
        .name = "vikunja_list_project_shares",
        .description = "List all share links for a project",
        .input_schema =
        \\{"type":"object","properties":{"project_id":{"type":"integer"}},"required":["project_id"]}
        ,
        .handler = handleListProjectShares,
    },
    .{
        .name = "vikunja_create_project_share",
        .description = "Create a share link for a project",
        .input_schema =
        \\{"type":"object","properties":{"project_id":{"type":"integer"},"right":{"type":"integer","enum":[0,1,2],"description":"0=read,1=write,2=admin"}},"required":["project_id"]}
        ,
        .handler = handleCreateProjectShare,
    },
    .{
        .name = "vikunja_get_view",
        .description = "Get a single project view (list/kanban/gantt/table) by ID",
        .input_schema =
        \\{"type":"object","properties":{"project_id":{"type":"integer"},"view_id":{"type":"integer"}},"required":["project_id","view_id"]}
        ,
        .handler = handleGetView,
    },
    .{
        .name = "vikunja_update_view",
        .description = "Update a project view (rename, change filter, set position)",
        .input_schema =
        \\{"type":"object","properties":{"project_id":{"type":"integer"},"view_id":{"type":"integer"},"title":{"type":"string"},"description":{"type":"string"},"view_kind":{"type":"string","enum":["list","kanban","gantt","table"]},"filter":{"type":"string","description":"Vikunja filter expression"},"position":{"type":"number"}},"required":["project_id","view_id"]}
        ,
        .handler = handleUpdateView,
    },
    .{
        .name = "vikunja_update_bucket",
        .description = "Update a Kanban bucket (rename, set WIP limit, reposition)",
        .input_schema =
        \\{"type":"object","properties":{"project_id":{"type":"integer"},"view_id":{"type":"integer"},"bucket_id":{"type":"integer"},"title":{"type":"string"},"limit":{"type":"integer","description":"Max number of tasks in the bucket (WIP limit)"},"position":{"type":"number"}},"required":["project_id","view_id","bucket_id"]}
        ,
        .handler = handleUpdateBucket,
    },
    .{
        .name = "vikunja_list_view_tasks",
        .description = "List tasks in a specific project view (paginated by the server)",
        .input_schema =
        \\{"type":"object","properties":{"project_id":{"type":"integer"},"view_id":{"type":"integer"}},"required":["project_id","view_id"]}
        ,
        .handler = handleListViewTasks,
    },
    .{
        .name = "vikunja_describe_project",
        .description = "Describe a project: title, all views, and — for kanban views — per-bucket task counts in a single call. Use this to get a high-level overview of a project's structure before drilling into specific tasks.",
        .input_schema =
        \\{"type":"object","properties":{"project_id":{"type":"integer"}},"required":["project_id"]}
        ,
        .handler = handleDescribeProject,
    },
    .{
        .name = "vikunja_list_project_users",
        .description = "List users with access to a project (via /projectusers)",
        .input_schema =
        \\{"type":"object","properties":{"project_id":{"type":"integer"}},"required":["project_id"]}
        ,
        .handler = handleListProjectUsers,
    },
    .{
        .name = "vikunja_add_project_user",
        .description = "Grant a user access to a project (read/write/admin)",
        .input_schema =
        \\{"type":"object","properties":{"project_id":{"type":"integer"},"username":{"type":"string"},"permission":{"type":"integer","enum":[0,1,2],"description":"0=read,1=write,2=admin"}},"required":["project_id","username"]}
        ,
        .handler = handleAddProjectUser,
    },
    .{
        .name = "vikunja_update_project_user",
        .description = "Change a user's permission level on a project",
        .input_schema =
        \\{"type":"object","properties":{"project_id":{"type":"integer"},"user_id":{"type":"integer"},"username":{"type":"string"},"permission":{"type":"integer","enum":[0,1,2],"description":"0=read,1=write,2=admin"}},"required":["project_id","user_id","username"]}
        ,
        .handler = handleUpdateProjectUser,
    },
    .{
        .name = "vikunja_remove_project_user",
        .description = "Remove a user's access to a project",
        .input_schema =
        \\{"type":"object","properties":{"project_id":{"type":"integer"},"user_id":{"type":"integer"}},"required":["project_id","user_id"]}
        ,
        .handler = handleRemoveProjectUser,
    },
    .{
        .name = "vikunja_list_project_teams",
        .description = "List teams with access to a project",
        .input_schema =
        \\{"type":"object","properties":{"project_id":{"type":"integer"}},"required":["project_id"]}
        ,
        .handler = handleListProjectTeams,
    },
    .{
        .name = "vikunja_add_project_team",
        .description = "Grant a team access to a project (read/write/admin)",
        .input_schema =
        \\{"type":"object","properties":{"project_id":{"type":"integer"},"team_id":{"type":"integer"},"permission":{"type":"integer","enum":[0,1,2],"description":"0=read,1=write,2=admin"}},"required":["project_id","team_id"]}
        ,
        .handler = handleAddProjectTeam,
    },
    .{
        .name = "vikunja_update_project_team",
        .description = "Change a team's permission level on a project",
        .input_schema =
        \\{"type":"object","properties":{"project_id":{"type":"integer"},"team_id":{"type":"integer"},"permission":{"type":"integer","enum":[0,1,2],"description":"0=read,1=write,2=admin"}},"required":["project_id","team_id"]}
        ,
        .handler = handleUpdateProjectTeam,
    },
    .{
        .name = "vikunja_remove_project_team",
        .description = "Remove a team's access to a project",
        .input_schema =
        \\{"type":"object","properties":{"project_id":{"type":"integer"},"team_id":{"type":"integer"}},"required":["project_id","team_id"]}
        ,
        .handler = handleRemoveProjectTeam,
    },
};

// ============================================================================
// Handlers
// ============================================================================

fn handleListProjects(arena: std.mem.Allocator, client: *Client, params: json.Value) ![]const u8 {
    _ = params;
    return listProjects(arena, client);
}

fn handleGetProject(arena: std.mem.Allocator, client: *Client, params: json.Value) ![]const u8 {
    const id = intParam(params, "id") orelse return error.MissingParam;
    return getProject(arena, client, id);
}

fn handleCreateProject(arena: std.mem.Allocator, client: *Client, params: json.Value) ![]const u8 {
    const title = strParam(params, "title") orelse return error.MissingParam;
    const req: ProjectCreate = .{
        .title = title,
        .description = strParam(params, "description"),
        .parent_project_id = intParam(params, "parent_project_id"),
    };
    return createProject(arena, client, req);
}

fn handleUpdateProject(arena: std.mem.Allocator, client: *Client, params: json.Value) ![]const u8 {
    const id = intParam(params, "id") orelse return error.MissingParam;
    const req: ProjectUpdate = .{
        .title = strParam(params, "title"),
        .description = strParam(params, "description"),
        .is_archived = boolParam(params, "is_archived"),
    };
    return updateProject(arena, client, id, req);
}

fn handleDeleteProject(arena: std.mem.Allocator, client: *Client, params: json.Value) ![]const u8 {
    const id = intParam(params, "id") orelse return error.MissingParam;
    try deleteProject(arena, client, id);
    return arena.dupe(u8, "true");
}

fn handleDuplicateProject(arena: std.mem.Allocator, client: *Client, params: json.Value) ![]const u8 {
    const id = intParam(params, "id") orelse return error.MissingParam;
    return duplicateProject(arena, client, id);
}

fn handleDeleteView(arena: std.mem.Allocator, client: *Client, params: json.Value) ![]const u8 {
    const project_id = intParam(params, "project_id") orelse return error.MissingParam;
    const view_id = intParam(params, "view_id") orelse return error.MissingParam;
    try deleteView(arena, client, project_id, view_id);
    return arena.dupe(u8, "true");
}

fn handleDeleteBucket(arena: std.mem.Allocator, client: *Client, params: json.Value) ![]const u8 {
    const project_id = intParam(params, "project_id") orelse return error.MissingParam;
    const view_id = intParam(params, "view_id") orelse return error.MissingParam;
    const bucket_id = intParam(params, "bucket_id") orelse return error.MissingParam;
    try deleteBucket(arena, client, project_id, view_id, bucket_id);
    return arena.dupe(u8, "true");
}

fn handleListViews(arena: std.mem.Allocator, client: *Client, params: json.Value) ![]const u8 {
    const project_id = intParam(params, "project_id") orelse return error.MissingParam;
    return listViews(arena, client, project_id);
}

fn handleCreateView(arena: std.mem.Allocator, client: *Client, params: json.Value) ![]const u8 {
    const project_id = intParam(params, "project_id") orelse return error.MissingParam;
    const title = strParam(params, "title") orelse return error.MissingParam;
    const kind_str = strParam(params, "view_kind") orelse "list";
    const kind = viewKindFromString(kind_str) catch .list;
    const req: ViewCreate = .{
        .title = title,
        .view_kind = kind,
        .description = strParam(params, "description"),
    };
    return createView(arena, client, project_id, req);
}

fn handleListBuckets(arena: std.mem.Allocator, client: *Client, params: json.Value) ![]const u8 {
    const project_id = intParam(params, "project_id") orelse return error.MissingParam;
    const view_id = intParam(params, "view_id") orelse return error.MissingParam;
    return listBuckets(arena, client, project_id, view_id);
}

fn handleCreateBucket(arena: std.mem.Allocator, client: *Client, params: json.Value) ![]const u8 {
    const project_id = intParam(params, "project_id") orelse return error.MissingParam;
    const view_id = intParam(params, "view_id") orelse return error.MissingParam;
    const title = strParam(params, "title") orelse return error.MissingParam;
    const req: BucketCreate = .{ .title = title };
    return createBucket(arena, client, project_id, view_id, req);
}

fn handleListProjectShares(arena: std.mem.Allocator, client: *Client, params: json.Value) ![]const u8 {
    const project_id = intParam(params, "project_id") orelse return error.MissingParam;
    return listShares(arena, client, project_id);
}

fn handleCreateProjectShare(arena: std.mem.Allocator, client: *Client, params: json.Value) ![]const u8 {
    const project_id = intParam(params, "project_id") orelse return error.MissingParam;
    const right = intParam(params, "right") orelse 0;
    const req: ProjectShareCreate = .{ .right = right };
    return createShare(arena, client, project_id, req);
}

fn handleGetView(arena: std.mem.Allocator, client: *Client, params: json.Value) ![]const u8 {
    const project_id = intParam(params, "project_id") orelse return error.MissingParam;
    const view_id = intParam(params, "view_id") orelse return error.MissingParam;
    return getView(arena, client, project_id, view_id);
}

fn handleUpdateView(arena: std.mem.Allocator, client: *Client, params: json.Value) ![]const u8 {
    const project_id = intParam(params, "project_id") orelse return error.MissingParam;
    const view_id = intParam(params, "view_id") orelse return error.MissingParam;
    const kind_str = strParam(params, "view_kind");
    const kind: ?ViewKind = if (kind_str) |s| viewKindFromString(s) catch null else null;
    const req: ViewUpdate = .{
        .title = strParam(params, "title"),
        .description = strParam(params, "description"),
        .view_kind = kind,
        .filter = strParam(params, "filter"),
        .position = params_mod.floatParam(params, "position"),
    };
    return updateView(arena, client, project_id, view_id, req);
}

fn handleUpdateBucket(arena: std.mem.Allocator, client: *Client, params: json.Value) ![]const u8 {
    const project_id = intParam(params, "project_id") orelse return error.MissingParam;
    const view_id = intParam(params, "view_id") orelse return error.MissingParam;
    const bucket_id = intParam(params, "bucket_id") orelse return error.MissingParam;
    const req: BucketUpdate = .{
        .title = strParam(params, "title"),
        .limit = intParam(params, "limit"),
        .position = params_mod.floatParam(params, "position"),
    };
    return updateBucket(arena, client, project_id, view_id, bucket_id, req);
}

fn handleListViewTasks(arena: std.mem.Allocator, client: *Client, params: json.Value) ![]const u8 {
    const project_id = intParam(params, "project_id") orelse return error.MissingParam;
    const view_id = intParam(params, "view_id") orelse return error.MissingParam;
    return listViewTasks(arena, client, project_id, view_id);
}

fn handleDescribeProject(arena: std.mem.Allocator, client: *Client, params: json.Value) ![]const u8 {
    const project_id = intParam(params, "project_id") orelse return error.MissingParam;
    return describeProject(arena, client, project_id);
}

fn handleListProjectUsers(arena: std.mem.Allocator, client: *Client, params: json.Value) ![]const u8 {
    const project_id = intParam(params, "project_id") orelse return error.MissingParam;
    return listProjectUsers(arena, client, project_id);
}

fn handleAddProjectUser(arena: std.mem.Allocator, client: *Client, params: json.Value) ![]const u8 {
    const project_id = intParam(params, "project_id") orelse return error.MissingParam;
    const username = strParam(params, "username") orelse return error.MissingParam;
    const permission = intParam(params, "permission") orelse 0;
    const req: ProjectUserPermission = .{ .username = username, .permission = permission };
    return addProjectUser(arena, client, project_id, req);
}

fn handleUpdateProjectUser(arena: std.mem.Allocator, client: *Client, params: json.Value) ![]const u8 {
    const project_id = intParam(params, "project_id") orelse return error.MissingParam;
    const user_id = intParam(params, "user_id") orelse return error.MissingParam;
    const username = strParam(params, "username") orelse return error.MissingParam;
    const permission = intParam(params, "permission") orelse 0;
    const req: ProjectUserPermission = .{ .username = username, .permission = permission };
    return updateProjectUser(arena, client, project_id, user_id, req);
}

fn handleRemoveProjectUser(arena: std.mem.Allocator, client: *Client, params: json.Value) ![]const u8 {
    const project_id = intParam(params, "project_id") orelse return error.MissingParam;
    const user_id = intParam(params, "user_id") orelse return error.MissingParam;
    try removeProjectUser(arena, client, project_id, user_id);
    return arena.dupe(u8, "true");
}

fn handleListProjectTeams(arena: std.mem.Allocator, client: *Client, params: json.Value) ![]const u8 {
    const project_id = intParam(params, "project_id") orelse return error.MissingParam;
    return listProjectTeams(arena, client, project_id);
}

fn handleAddProjectTeam(arena: std.mem.Allocator, client: *Client, params: json.Value) ![]const u8 {
    const project_id = intParam(params, "project_id") orelse return error.MissingParam;
    const team_id = intParam(params, "team_id") orelse return error.MissingParam;
    const permission = intParam(params, "permission") orelse 0;
    const req: ProjectTeamPermission = .{ .team_id = team_id, .permission = permission };
    return addProjectTeam(arena, client, project_id, req);
}

fn handleUpdateProjectTeam(arena: std.mem.Allocator, client: *Client, params: json.Value) ![]const u8 {
    const project_id = intParam(params, "project_id") orelse return error.MissingParam;
    const team_id = intParam(params, "team_id") orelse return error.MissingParam;
    const permission = intParam(params, "permission") orelse 0;
    const req: ProjectTeamPermission = .{ .team_id = team_id, .permission = permission };
    return updateProjectTeam(arena, client, project_id, team_id, req);
}

fn handleRemoveProjectTeam(arena: std.mem.Allocator, client: *Client, params: json.Value) ![]const u8 {
    const project_id = intParam(params, "project_id") orelse return error.MissingParam;
    const team_id = intParam(params, "team_id") orelse return error.MissingParam;
    try removeProjectTeam(arena, client, project_id, team_id);
    return arena.dupe(u8, "true");
}

// ============================================================================
// Tests
// ============================================================================

test "ProjectCreate serializes correctly" {
    const allocator = std.testing.allocator;
    const project: ProjectCreate = .{
        .title = "Test project",
    };

    const json_str = try std.json.Stringify.valueAlloc(allocator, project, .{});
    defer allocator.free(json_str);

    try std.testing.expect(std.mem.indexOf(u8, json_str, "Test project") != null);
}

test "ViewKind enum values" {
    try std.testing.expectEqual(@as(i32, 0), @intFromEnum(ViewKind.list));
    try std.testing.expectEqual(@as(i32, 1), @intFromEnum(ViewKind.kanban));
    try std.testing.expectEqual(@as(i32, 2), @intFromEnum(ViewKind.gantt));
    try std.testing.expectEqual(@as(i32, 3), @intFromEnum(ViewKind.table));
}

test "viewKindFromString" {
    try std.testing.expectEqual(ViewKind.list, try viewKindFromString("list"));
    try std.testing.expectEqual(ViewKind.kanban, try viewKindFromString("kanban"));
    try std.testing.expectError(error.UnknownViewKind, viewKindFromString("bogus"));
}

test "formatKanbanBuckets: produces per-bucket lines and total" {
    const response =
        \\[{"id":12,"title":"To-Do","count":3,"tasks":[{"id":1},{"id":2},{"id":3}]},
        \\{"id":13,"title":"Doing","count":2,"tasks":[{"id":4},{"id":5}]},
        \\{"id":14,"title":"Done","count":8,"tasks":[]}]
    ;

    var out: std.ArrayList(u8) = .empty;
    var aw: std.Io.Writer.Allocating = .fromArrayList(std.heap.page_allocator, &out);
    defer aw.deinit();
    try formatKanbanBuckets(&aw.writer, response);
    const result = try aw.toOwnedSlice();
    defer std.heap.page_allocator.free(result);

    try std.testing.expect(std.mem.indexOf(u8, result, "To-Do (bucket 12): 3 tasks") != null);
    try std.testing.expect(std.mem.indexOf(u8, result, "Doing (bucket 13): 2 tasks") != null);
    try std.testing.expect(std.mem.indexOf(u8, result, "Done (bucket 14): 8 tasks") != null);
    try std.testing.expect(std.mem.indexOf(u8, result, "Total: 13 tasks in 3 buckets") != null);
}

test "formatKanbanBuckets: counts tasks array when count field is missing" {
    const response =
        \\[{"id":1,"title":"Backlog","tasks":[{"id":1},{"id":2},{"id":3},{"id":4},{"id":5}]}]
    ;

    var out: std.ArrayList(u8) = .empty;
    var aw: std.Io.Writer.Allocating = .fromArrayList(std.heap.page_allocator, &out);
    defer aw.deinit();
    try formatKanbanBuckets(&aw.writer, response);
    const result = try aw.toOwnedSlice();
    defer std.heap.page_allocator.free(result);

    try std.testing.expect(std.mem.indexOf(u8, result, "Backlog (bucket 1): 5 tasks") != null);
    try std.testing.expect(std.mem.indexOf(u8, result, "Total: 5 tasks in 1 bucket") != null);
}

test "formatKanbanBuckets: pluralizes correctly for 1 task" {
    const response =
        \\[{"id":1,"title":"Solo","count":1,"tasks":[]}]
    ;

    var out: std.ArrayList(u8) = .empty;
    var aw: std.Io.Writer.Allocating = .fromArrayList(std.heap.page_allocator, &out);
    defer aw.deinit();
    try formatKanbanBuckets(&aw.writer, response);
    const result = try aw.toOwnedSlice();
    defer std.heap.page_allocator.free(result);

    try std.testing.expect(std.mem.indexOf(u8, result, "Solo (bucket 1): 1 task\n") != null);
    try std.testing.expect(std.mem.indexOf(u8, result, "Total: 1 task in 1 bucket") != null);
}
