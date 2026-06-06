const std = @import("std");
const http = @import("client");
const mcp = @import("mcp");
const params_mod = @import("params");
const Client = http.Client;
const json = std.json;

const intParam = params_mod.intParam;
const strParam = params_mod.strParam;
const boolParam = params_mod.boolParam;
const intArrayParam = params_mod.intArrayParam;

fn encodeQueryComponent(arena: std.mem.Allocator, raw: []const u8) ![]u8 {
    var out: std.ArrayList(u8) = .empty;
    var aw: std.Io.Writer.Allocating = .fromArrayList(arena, &out);
    errdefer aw.deinit();
    try std.Uri.Component.formatQuery(.{ .raw = raw }, &aw.writer);
    return aw.toOwnedSlice();
}

fn combineProjectFilter(arena: std.mem.Allocator, project_id: i64, filter: ?[]const u8) ![]const u8 {
    if (filter) |f| {
        return std.fmt.allocPrint(arena, "project_id = {} && ({s})", .{ project_id, f });
    }
    return std.fmt.allocPrint(arena, "project_id = {}", .{project_id});
}

// ============================================================================
// Types
// ============================================================================

/// Task entity
pub const Task = struct {
    id: i64,
    title: []const u8,
    description: ?[]const u8,

    // Status
    done: bool,
    is_favorite: bool,
    priority: ?i32,

    // Dates
    due_date: ?[]const u8,
    start_date: ?[]const u8,
    end_date: ?[]const u8,

    // Position and organization
    position: ?f64,
    project_id: i64,
    bucket_id: ?i64,
    percent_done: ?f64,

    // Metadata
    created_by: ?User,
    created: ?[]const u8,
    updated: ?[]const u8,

    // Relations
    assignees: ?[]User,
    labels: ?[]Label,
};

/// Priority levels — stored as integer in JSON.
pub const Priority = enum(i32) {
    unset = 0,
    low = 1,
    medium = 2,
    high = 3,
    urgent = 4,
    critical = 5,
};

/// Create task request
pub const TaskCreate = struct {
    title: []const u8,
    description: ?[]const u8 = null,
    project_id: i64,
    due_date: ?[]const u8 = null,
    priority: ?i32 = null,
    bucket_id: ?i64 = null,
};

/// Update task request
pub const TaskUpdate = struct {
    title: ?[]const u8 = null,
    description: ?[]const u8 = null,
    done: ?bool = null,
    is_favorite: ?bool = null,
    priority: ?i32 = null,
    due_date: ?[]const u8 = null,
    start_date: ?[]const u8 = null,
    end_date: ?[]const u8 = null,
    bucket_id: ?i64 = null,
    position: ?f64 = null,
    percent_done: ?f64 = null,
};

/// Task relation
pub const TaskRelation = struct {
    id: i64,
    task_id: i64,
    other_task_id: i64,
    relation_kind: []const u8,
    created: ?[]const u8,
};

/// Relation kinds — plain enum; use @tagName() for the API string.
pub const RelationKind = enum {
    subtask,
    parenttask,
    related,
    duplicateof,
    blocking,
    blocked,
    precedes,
    follows,
};

/// Comment entity
pub const Comment = struct {
    id: i64,
    task_id: i64,
    author: ?User,
    comment: []const u8,
    created: ?[]const u8,
    updated: ?[]const u8,
};

/// User reference
pub const User = struct {
    id: i64,
    username: ?[]const u8,
    name: ?[]const u8,
    email: ?[]const u8,
};

/// Label reference
pub const Label = struct {
    id: i64,
    title: ?[]const u8,
    hex_color: ?[]const u8,
};

// ============================================================================
// API Functions — all return arena-owned []u8 (raw JSON body).
// ============================================================================

/// Maximum tasks fetched per page. Vikunja's server-side max is 50.
const PAGE_SIZE = 50;

/// Count the number of items in a JSON array response by parsing it
/// (more reliable than brace-counting, which is fooled by `{` / `}`
/// inside string values).
pub fn countJsonArray(arena: std.mem.Allocator, body: []const u8) !usize {
    const trimmed = std.mem.trim(u8, body, " \t\r\n");
    if (trimmed.len < 2) return 0;
    const parsed = std.json.parseFromSlice(json.Value, arena, trimmed, .{}) catch return 0;
    defer parsed.deinit();
    if (parsed.value != .array) return 0;
    return parsed.value.array.items.len;
}

/// Strip the outer `[ ... ]` from a JSON array body. The returned slice
/// references memory inside `body`; no allocation.
fn jsonArrayInner(body: []const u8) []const u8 {
    const trimmed = std.mem.trim(u8, body, " \t\r\n");
    if (trimmed.len < 2 or trimmed[0] != '[' or trimmed[trimmed.len - 1] != ']') return "";
    const inner = trimmed[1 .. trimmed.len - 1];
    return std.mem.trim(u8, inner, " \t\r\n");
}

/// List all tasks (with optional filter), paginating through all pages.
/// Returns a JSON array string combining all pages.
pub fn listTasks(arena: std.mem.Allocator, client: *Client, filter: ?[]const u8) ![]u8 {
    var all: std.ArrayList(u8) = .empty;
    var aw: std.Io.Writer.Allocating = .fromArrayList(arena, &all);
    const w = &aw.writer;
    try w.writeByte('[');
    var page: u32 = 1;
    var total: usize = 0;
    while (true) {
        const path = if (filter) |f| blk: {
            const encoded = try encodeQueryComponent(arena, f);
            break :blk try std.fmt.allocPrint(arena, "/tasks?page={}&per_page={}&filter={s}", .{ page, PAGE_SIZE, encoded });
        } else try std.fmt.allocPrint(arena, "/tasks?page={}&per_page={}", .{ page, PAGE_SIZE });

        const body = try client.get(arena, path);

        const stripped = jsonArrayInner(body);
        if (stripped.len == 0) break; // empty page — done

        const item_count = try countJsonArray(arena, body);

        if (total > 0) try w.writeByte(',');
        try w.writeAll(stripped);
        total += item_count;

        if (item_count < PAGE_SIZE) break; // last page
        page += 1;
    }
    try w.writeByte(']');
    return aw.toOwnedSlice();
}

/// Count all tasks matching an optional filter, paginating through all pages.
/// Returns the total count as a usize.
pub fn countTasks(arena: std.mem.Allocator, client: *Client, filter: ?[]const u8) !usize {
    var page: u32 = 1;
    var total: usize = 0;
    while (true) {
        const path = if (filter) |f| blk: {
            const encoded = try encodeQueryComponent(arena, f);
            break :blk try std.fmt.allocPrint(arena, "/tasks?page={}&per_page={}&filter={s}", .{ page, PAGE_SIZE, encoded });
        } else try std.fmt.allocPrint(arena, "/tasks?page={}&per_page={}", .{ page, PAGE_SIZE });

        const body = try client.get(arena, path);
        if (jsonArrayInner(body).len == 0) break;

        const item_count = try countJsonArray(arena, body);
        total += item_count;
        if (item_count < PAGE_SIZE) break;
        page += 1;
    }
    return total;
}

/// Count tasks in a project, paginating through all pages.
/// Returns the total count as a usize.
pub fn countProjectTasks(arena: std.mem.Allocator, client: *Client, project_id: i64) !usize {
    const filter = try combineProjectFilter(arena, project_id, null);
    return countTasks(arena, client, filter);
}

/// List tasks in a project, paginating through all pages.
/// Returns a JSON array string combining all pages.
pub fn listProjectTasks(arena: std.mem.Allocator, client: *Client, project_id: i64, _: ?u32) ![]u8 {
    const filter = try combineProjectFilter(arena, project_id, null);
    return listTasks(arena, client, filter);
}

/// Get a single task — returns raw JSON body
pub fn getTask(arena: std.mem.Allocator, client: *Client, id: i64) ![]u8 {
    var path_buf: [64]u8 = undefined;
    const path = try std.fmt.bufPrint(&path_buf, "/tasks/{}", .{id});
    return client.get(arena, path);
}

/// Create a task — returns raw JSON body
pub fn createTask(arena: std.mem.Allocator, client: *Client, task: TaskCreate) ![]u8 {
    var path_buf: [64]u8 = undefined;
    const path = try std.fmt.bufPrint(&path_buf, "/projects/{}/tasks", .{task.project_id});
    const body = try std.json.Stringify.valueAlloc(arena, task, .{});
    return client.put(arena, path, body);
}

/// Update a task — returns raw JSON body
pub fn updateTask(arena: std.mem.Allocator, client: *Client, id: i64, update: TaskUpdate) ![]u8 {
    var path_buf: [64]u8 = undefined;
    const path = try std.fmt.bufPrint(&path_buf, "/tasks/{}", .{id});
    const body = try std.json.Stringify.valueAlloc(arena, update, .{});
    return client.post(arena, path, body);
}

/// Delete a task
pub fn deleteTask(arena: std.mem.Allocator, client: *Client, id: i64) !void {
    var path_buf: [64]u8 = undefined;
    const path = try std.fmt.bufPrint(&path_buf, "/tasks/{}", .{id});
    try client.delete(arena, path);
}

/// Mark task as done — returns raw JSON body
pub fn completeTask(arena: std.mem.Allocator, client: *Client, id: i64) ![]u8 {
    return updateTask(arena, client, id, .{ .done = true });
}

/// Add comment to task — returns raw JSON body.
/// Uses json.stringifyAlloc to safely escape the comment text.
pub fn addComment(arena: std.mem.Allocator, client: *Client, task_id: i64, comment: []const u8) ![]u8 {
    var path_buf: [64]u8 = undefined;
    const path = try std.fmt.bufPrint(&path_buf, "/tasks/{}/comments", .{task_id});

    // Safe JSON serialization — no raw string injection.
    const CommentRequest = struct { comment: []const u8 };
    const body = try std.json.Stringify.valueAlloc(arena, CommentRequest{ .comment = comment }, .{});

    return client.put(arena, path, body);
}

/// List assignees for a task — returns raw JSON body.
/// Uses the dedicated GET /tasks/{taskID}/assignees endpoint which is
/// the authoritative source and avoids the overhead of fetching the
/// entire task object just to read its assignees sub-field.
pub fn listAssignees(arena: std.mem.Allocator, client: *Client, task_id: i64) ![]u8 {
    var path_buf: [64]u8 = undefined;
    const path = try std.fmt.bufPrint(&path_buf, "/tasks/{}/assignees", .{task_id});
    return client.get(arena, path);
}

/// Assign a user to a task — returns raw JSON body
pub fn assignTask(arena: std.mem.Allocator, client: *Client, task_id: i64, user_id: i64) ![]u8 {
    var path_buf: [64]u8 = undefined;
    const path = try std.fmt.bufPrint(&path_buf, "/tasks/{}/assignees", .{task_id});
    const AssignRequest = struct { user_id: i64 };
    const body = try std.json.Stringify.valueAlloc(arena, AssignRequest{ .user_id = user_id }, .{});
    return client.put(arena, path, body);
}

/// Remove an assignee from a task
pub fn unassignTask(arena: std.mem.Allocator, client: *Client, task_id: i64, user_id: i64) !void {
    var path_buf: [128]u8 = undefined;
    const path = try std.fmt.bufPrint(&path_buf, "/tasks/{}/assignees/{}", .{ task_id, user_id });
    try client.delete(arena, path);
}

/// Request body for moving a task to a bucket
pub const TaskBucket = struct {
    task_id: i64,
    project_view_id: i64,
};

/// Move a task to a different bucket — returns raw JSON body.
/// Uses POST /projects/{project}/views/{view}/buckets/{bucket}/tasks
pub fn moveTaskToBucket(arena: std.mem.Allocator, client: *Client, project_id: i64, view_id: i64, bucket_id: i64, task_id: i64, project_view_id: i64) ![]u8 {
    var path_buf: [192]u8 = undefined;
    const path = try std.fmt.bufPrint(&path_buf, "/projects/{}/views/{}/buckets/{}/tasks", .{ project_id, view_id, bucket_id });
    const req: TaskBucket = .{
        .task_id = task_id,
        .project_view_id = project_view_id,
    };
    const body = try std.json.Stringify.valueAlloc(arena, req, .{});
    return client.post(arena, path, body);
}

/// List tasks in a specific Kanban bucket — returns raw JSON array of tasks.
///
/// Uses the canonical kanban endpoint `GET /projects/{id}/views/{view}/tasks`,
/// which for kanban views returns an array of bucket objects (each with a `tasks`
/// field). We then find the requested bucket and return its tasks array.
///
/// This is the only reliable way to get exactly the tasks in one column like "Doing":
/// - The `bucket_id` field on a Task is *only populated when accessed via a view with buckets* (per swagger).
/// - The standalone `/buckets/{b}/tasks` endpoint only supports POST (for moving).
/// - Filtering `/tasks?filter=bucket_id = N` does not work consistently across Vikunja versions.
///
/// Returns `error.BucketNotFound` if the bucket ID is not present in the view response.
pub fn listBucketTasks(arena: std.mem.Allocator, client: *Client, project_id: i64, view_id: i64, bucket_id: i64) ![]u8 {
    var path_buf: [128]u8 = undefined;
    const path = try std.fmt.bufPrint(&path_buf, "/projects/{}/views/{}/tasks", .{ project_id, view_id });
    const body = try client.get(arena, path);
    return extractBucketTasks(arena, body, bucket_id);
}

/// Pure helper: extract the tasks array for a given bucket ID from the
/// kanban view endpoint response. Returns `error.BucketNotFound` if the
/// bucket ID is not present.
pub fn extractBucketTasks(arena: std.mem.Allocator, response: []const u8, bucket_id: i64) ![]u8 {
    const parsed = try std.json.parseFromSlice(json.Value, arena, response, .{});
    if (parsed.value != .array) return error.InvalidResponse;

    for (parsed.value.array.items) |bucket| {
        if (bucket != .object) continue;
        const id_val = bucket.object.get("id") orelse continue;
        const id_int: i64 = switch (id_val) {
            .integer => |i| @as(i64, i),
            .float => |f| @as(i64, @intFromFloat(f)),
            else => continue,
        };
        if (id_int != bucket_id) continue;

        const tasks_val = bucket.object.get("tasks") orelse return arena.dupe(u8, "[]");
        return std.json.Stringify.valueAlloc(arena, tasks_val, .{});
    }

    return error.BucketNotFound;
}

/// Delete a relation between two tasks
pub fn deleteRelation(arena: std.mem.Allocator, client: *Client, task_id: i64, other_task_id: i64, kind: RelationKind) !void {
    const path = try std.fmt.allocPrint(arena, "/tasks/{}/relations/{s}/{}", .{ task_id, @tagName(kind), other_task_id });
    try client.delete(arena, path);
}

/// Create task relation — returns raw JSON body.
pub fn createRelation(arena: std.mem.Allocator, client: *Client, task_id: i64, other_task_id: i64, kind: RelationKind) ![]u8 {
    var path_buf: [64]u8 = undefined;
    const path = try std.fmt.bufPrint(&path_buf, "/tasks/{}/relations", .{task_id});

    const RelationRequest = struct {
        other_task_id: i64,
        relation_kind: []const u8,
    };
    const body = try std.json.Stringify.valueAlloc(arena, RelationRequest{
        .other_task_id = other_task_id,
        .relation_kind = @tagName(kind),
    }, .{});

    return client.put(arena, path, body);
}

/// List comments on a task — returns raw JSON body
pub fn listComments(arena: std.mem.Allocator, client: *Client, task_id: i64) ![]u8 {
    var path_buf: [64]u8 = undefined;
    const path = try std.fmt.bufPrint(&path_buf, "/tasks/{}/comments", .{task_id});
    return client.get(arena, path);
}

/// Get a single comment by ID — returns raw JSON body.
/// GET /tasks/{taskID}/comments/{commentID}
pub fn getComment(arena: std.mem.Allocator, client: *Client, task_id: i64, comment_id: i64) ![]u8 {
    var path_buf: [128]u8 = undefined;
    const path = try std.fmt.bufPrint(&path_buf, "/tasks/{}/comments/{}", .{ task_id, comment_id });
    return client.get(arena, path);
}

/// Update a comment — returns raw JSON body.
/// POST /tasks/{taskID}/comments/{commentID}
pub fn editComment(arena: std.mem.Allocator, client: *Client, task_id: i64, comment_id: i64, comment: []const u8) ![]u8 {
    var path_buf: [128]u8 = undefined;
    const path = try std.fmt.bufPrint(&path_buf, "/tasks/{}/comments/{}", .{ task_id, comment_id });
    const CommentRequest = struct { comment: []const u8 };
    const body = try std.json.Stringify.valueAlloc(arena, CommentRequest{ .comment = comment }, .{});
    return client.post(arena, path, body);
}

/// Delete a comment — returns void.
/// DELETE /tasks/{taskID}/comments/{commentID}
pub fn deleteComment(arena: std.mem.Allocator, client: *Client, task_id: i64, comment_id: i64) !void {
    var path_buf: [128]u8 = undefined;
    const path = try std.fmt.bufPrint(&path_buf, "/tasks/{}/comments/{}", .{ task_id, comment_id });
    try client.delete(arena, path);
}

/// Mark a task as read for the current user.
/// POST /tasks/{projecttask}/read
pub fn markTaskRead(arena: std.mem.Allocator, client: *Client, task_id: i64) !void {
    var path_buf: [64]u8 = undefined;
    const path = try std.fmt.bufPrint(&path_buf, "/tasks/{}/read", .{task_id});
    _ = try client.post(arena, path, "{}");
}

/// Duplicate a task — returns raw JSON body.
/// PUT /tasks/{taskID}/duplicate
pub fn duplicateTask(arena: std.mem.Allocator, client: *Client, task_id: i64) ![]u8 {
    var path_buf: [64]u8 = undefined;
    const path = try std.fmt.bufPrint(&path_buf, "/tasks/{}/duplicate", .{task_id});
    return client.put(arena, path, "{}");
}

/// Update a task's position within a view.
/// POST /tasks/{id}/position with body { task_id, project_view_id, position }
pub fn updateTaskPosition(arena: std.mem.Allocator, client: *Client, task_id: i64, project_view_id: i64, position: f64) ![]u8 {
    var path_buf: [64]u8 = undefined;
    const path = try std.fmt.bufPrint(&path_buf, "/tasks/{}/position", .{task_id});
    const PositionRequest = struct {
        task_id: i64,
        project_view_id: i64,
        position: f64,
    };
    const body = try std.json.Stringify.valueAlloc(arena, PositionRequest{
        .task_id = task_id,
        .project_view_id = project_view_id,
        .position = position,
    }, .{});
    return client.post(arena, path, body);
}

/// Bulk-update multiple tasks. Accepts a JSON array of partial task objects
/// each with at least an `id` field, plus the fields to update.
/// POST /tasks/bulk
pub fn bulkUpdateTasks(arena: std.mem.Allocator, client: *Client, tasks_json: []const u8) ![]u8 {
    return client.post(arena, "/tasks/bulk", tasks_json);
}

/// Add multiple assignees to a task at once.
/// POST /tasks/{taskID}/assignees/bulk
pub fn bulkAssignTask(arena: std.mem.Allocator, client: *Client, task_id: i64, user_ids: []const i64) ![]u8 {
    var path_buf: [64]u8 = undefined;
    const path = try std.fmt.bufPrint(&path_buf, "/tasks/{}/assignees/bulk", .{task_id});
    const AssigneeRequest = struct { user_ids: []const i64 };
    const body = try std.json.Stringify.valueAlloc(arena, AssigneeRequest{ .user_ids = user_ids }, .{});
    return client.post(arena, path, body);
}

/// Get all labels on a task — returns raw JSON body.
/// GET /tasks/{task}/labels
pub fn getTaskLabels(arena: std.mem.Allocator, client: *Client, task_id: i64) ![]u8 {
    var path_buf: [64]u8 = undefined;
    const path = try std.fmt.bufPrint(&path_buf, "/tasks/{}/labels", .{task_id});
    return client.get(arena, path);
}

/// Replace all labels on a task with the given set.
/// POST /tasks/{taskID}/labels/bulk with body { labels: [{label_id}, ...] }
pub fn bulkUpdateTaskLabels(arena: std.mem.Allocator, client: *Client, task_id: i64, label_ids: []const i64) ![]u8 {
    var path_buf: [64]u8 = undefined;
    const path = try std.fmt.bufPrint(&path_buf, "/tasks/{}/labels/bulk", .{task_id});
    const LabelUpdateRequest = struct { labels: []const i64 };
    const body = try std.json.Stringify.valueAlloc(arena, LabelUpdateRequest{ .labels = label_ids }, .{});
    return client.post(arena, path, body);
}

/// List attachments on a task — returns raw JSON body.
/// GET /tasks/{id}/attachments
pub fn listAttachments(arena: std.mem.Allocator, client: *Client, task_id: i64) ![]u8 {
    var path_buf: [64]u8 = undefined;
    const path = try std.fmt.bufPrint(&path_buf, "/tasks/{}/attachments", .{task_id});
    return client.get(arena, path);
}

/// Get a single attachment's metadata — returns raw JSON body.
/// GET /tasks/{id}/attachments/{attachmentID}
pub fn getAttachment(arena: std.mem.Allocator, client: *Client, task_id: i64, attachment_id: i64) ![]u8 {
    var path_buf: [128]u8 = undefined;
    const path = try std.fmt.bufPrint(&path_buf, "/tasks/{}/attachments/{}", .{ task_id, attachment_id });
    return client.get(arena, path);
}

/// Delete a task attachment.
/// DELETE /tasks/{id}/attachments/{attachmentID}
pub fn deleteAttachment(arena: std.mem.Allocator, client: *Client, task_id: i64, attachment_id: i64) !void {
    var path_buf: [128]u8 = undefined;
    const path = try std.fmt.bufPrint(&path_buf, "/tasks/{}/attachments/{}", .{ task_id, attachment_id });
    try client.delete(arena, path);
}

// ============================================================================
// MCP Tool Definitions
// ============================================================================

pub const tools = [_]mcp.Server.Tool{
    .{
        .name = "vikunja_list_tasks",
        .description = "List all tasks with optional filter expression. Paginates automatically to return all results.",
        .input_schema =
        \\{"type":"object","properties":{"filter":{"type":"string","description":"Vikunja filter query (e.g. 'done = false && priority >= 3')"},"project_id":{"type":"integer","description":"Limit to a specific project"}}}
        ,
        .handler = handleListTasks,
    },
    .{
        .name = "vikunja_count_tasks",
        .description = "Count tasks with optional filter or project_id. Returns a single integer. Use this instead of vikunja_list_tasks when you only need a count.",
        .input_schema =
        \\{"type":"object","properties":{"filter":{"type":"string","description":"Vikunja filter query (e.g. 'done = true')"},"project_id":{"type":"integer","description":"Limit to a specific project"}}}
        ,
        .handler = handleCountTasks,
    },
    .{
        .name = "vikunja_get_task",
        .description = "Get details of a specific task",
        .input_schema =
        \\{"type":"object","properties":{"id":{"type":"integer"}},"required":["id"]}
        ,
        .handler = handleGetTask,
    },
    .{
        .name = "vikunja_create_task",
        .description = "Create a new task in a project. Optionally specify a bucket_id to place it directly into a Kanban column.",
        .input_schema =
        \\{"type":"object","properties":{"title":{"type":"string"},"project_id":{"type":"integer"},"description":{"type":"string"},"priority":{"type":"integer","minimum":0,"maximum":5},"due_date":{"type":"string","description":"RFC3339 datetime"},"bucket_id":{"type":"integer","description":"Bucket ID to place the task in (for Kanban views)"}},"required":["title","project_id"]}
        ,
        .handler = handleCreateTask,
    },
    .{
        .name = "vikunja_update_task",
        .description = "Update an existing task. Supports the full set of updatable fields.",
        .input_schema =
        \\{"type":"object","properties":{"id":{"type":"integer","description":"The task ID to update (required)"},"title":{"type":"string"},"description":{"type":"string"},"done":{"type":"boolean"},"is_favorite":{"type":"boolean"},"priority":{"type":"integer","minimum":0,"maximum":5},"due_date":{"type":"string","description":"RFC3339 datetime"},"start_date":{"type":"string","description":"RFC3339 datetime"},"end_date":{"type":"string","description":"RFC3339 datetime"},"bucket_id":{"type":"integer","description":"Move the task to a different Kanban bucket"},"position":{"type":"number","description":"Position within the view (use update_task_position for the dedicated endpoint)"},"percent_done":{"type":"number","description":"0-1 progress"}},"required":["id"]}
        ,
        .handler = handleUpdateTask,
    },
    .{
        .name = "vikunja_delete_task",
        .description = "Delete a task permanently",
        .input_schema =
        \\{"type":"object","properties":{"id":{"type":"integer"}},"required":["id"]}
        ,
        .handler = handleDeleteTask,
    },
    .{
        .name = "vikunja_complete_task",
        .description = "Mark a task as done",
        .input_schema =
        \\{"type":"object","properties":{"id":{"type":"integer"}},"required":["id"]}
        ,
        .handler = handleCompleteTask,
    },
    .{
        .name = "vikunja_add_comment",
        .description = "Add a comment to a task",
        .input_schema =
        \\{"type":"object","properties":{"task_id":{"type":"integer"},"comment":{"type":"string"}},"required":["task_id","comment"]}
        ,
        .handler = handleAddComment,
    },
    .{
        .name = "vikunja_list_comments",
        .description = "List all comments on a task",
        .input_schema =
        \\{"type":"object","properties":{"task_id":{"type":"integer"}},"required":["task_id"]}
        ,
        .handler = handleListComments,
    },
    .{
        .name = "vikunja_list_assignees",
        .description = "List all assignees of a task",
        .input_schema =
        \\{"type":"object","properties":{"task_id":{"type":"integer"}},"required":["task_id"]}
        ,
        .handler = handleListAssignees,
    },
    .{
        .name = "vikunja_assign_task",
        .description = "Assign a user to a task",
        .input_schema =
        \\{"type":"object","properties":{"task_id":{"type":"integer"},"user_id":{"type":"integer"}},"required":["task_id","user_id"]}
        ,
        .handler = handleAssignTask,
    },
    .{
        .name = "vikunja_unassign_task",
        .description = "Remove a user assignment from a task",
        .input_schema =
        \\{"type":"object","properties":{"task_id":{"type":"integer"},"user_id":{"type":"integer"}},"required":["task_id","user_id"]}
        ,
        .handler = handleUnassignTask,
    },
    .{
        .name = "vikunja_create_relation",
        .description = "Create a relation between two tasks (e.g. subtask, blocking, related)",
        .input_schema =
        \\{"type":"object","properties":{"task_id":{"type":"integer"},"other_task_id":{"type":"integer"},"relation_kind":{"type":"string","enum":["subtask","parenttask","related","duplicateof","blocking","blocked","precedes","follows"]}},"required":["task_id","other_task_id","relation_kind"]}
        ,
        .handler = handleCreateRelation,
    },
    .{
        .name = "vikunja_delete_relation",
        .description = "Delete a relation between two tasks",
        .input_schema =
        \\{"type":"object","properties":{"task_id":{"type":"integer"},"other_task_id":{"type":"integer"},"relation_kind":{"type":"string","enum":["subtask","parenttask","related","duplicateof","blocking","blocked","precedes","follows"]}},"required":["task_id","other_task_id","relation_kind"]}
        ,
        .handler = handleDeleteRelation,
    },
    .{
        .name = "vikunja_move_task_to_bucket",
        .description = "Move a task to a specific bucket (column) in a Kanban view. The task will appear in the target bucket.",
        .input_schema =
        \\{"type":"object","properties":{"project_id":{"type":"integer","description":"The project ID"},"view_id":{"type":"integer","description":"The Kanban view ID"},"bucket_id":{"type":"integer","description":"The target bucket ID to move the task into"},"task_id":{"type":"integer","description":"The task ID to move"},"project_view_id":{"type":"integer","description":"The project view ID (usually same as view_id)"}},"required":["project_id","view_id","bucket_id","task_id","project_view_id"]}
        ,
        .handler = handleMoveTaskToBucket,
    },
    .{
        .name = "vikunja_list_bucket_tasks",
        .description = "List all tasks currently in a specific Kanban bucket (column). This is the reliable way to get exactly the tasks in one column such as 'Doing'.",
        .input_schema =
        \\{"type":"object","properties":{"project_id":{"type":"integer","description":"The project ID"},"view_id":{"type":"integer","description":"The Kanban view ID"},"bucket_id":{"type":"integer","description":"The bucket/column ID"}},"required":["project_id","view_id","bucket_id"]}
        ,
        .handler = handleListBucketTasks,
    },
    .{
        .name = "vikunja_get_comment",
        .description = "Get a single comment on a task",
        .input_schema =
        \\{"type":"object","properties":{"task_id":{"type":"integer"},"comment_id":{"type":"integer"}},"required":["task_id","comment_id"]}
        ,
        .handler = handleGetComment,
    },
    .{
        .name = "vikunja_edit_comment",
        .description = "Edit a comment on a task",
        .input_schema =
        \\{"type":"object","properties":{"task_id":{"type":"integer"},"comment_id":{"type":"integer"},"comment":{"type":"string"}},"required":["task_id","comment_id","comment"]}
        ,
        .handler = handleEditComment,
    },
    .{
        .name = "vikunja_delete_comment",
        .description = "Delete a comment from a task",
        .input_schema =
        \\{"type":"object","properties":{"task_id":{"type":"integer"},"comment_id":{"type":"integer"}},"required":["task_id","comment_id"]}
        ,
        .handler = handleDeleteComment,
    },
    .{
        .name = "vikunja_mark_task_read",
        .description = "Mark a task as read for the current user",
        .input_schema =
        \\{"type":"object","properties":{"task_id":{"type":"integer"}},"required":["task_id"]}
        ,
        .handler = handleMarkTaskRead,
    },
    .{
        .name = "vikunja_duplicate_task",
        .description = "Duplicate a task. Returns the new task object.",
        .input_schema =
        \\{"type":"object","properties":{"task_id":{"type":"integer"}},"required":["task_id"]}
        ,
        .handler = handleDuplicateTask,
    },
    .{
        .name = "vikunja_update_task_position",
        .description = "Update a task's position within a view (for drag-and-drop reordering)",
        .input_schema =
        \\{"type":"object","properties":{"task_id":{"type":"integer"},"project_view_id":{"type":"integer"},"position":{"type":"number","description":"Target position in the view"}},"required":["task_id","project_view_id","position"]}
        ,
        .handler = handleUpdateTaskPosition,
    },
    .{
        .name = "vikunja_bulk_update_tasks",
        .description = "Bulk-update multiple tasks at once. Pass `tasks` as a JSON array of partial task objects, each with an `id` and the fields to update.",
        .input_schema =
        \\{"type":"object","properties":{"tasks":{"type":"array","items":{"type":"object"},"description":"JSON array of partial task objects, each containing an 'id' field plus the fields to update (e.g. 'done', 'priority', 'bucket_id', 'position')."}},"required":["tasks"]}
        ,
        .handler = handleBulkUpdateTasks,
    },
    .{
        .name = "vikunja_bulk_assign_task",
        .description = "Add multiple assignees to a task at once",
        .input_schema =
        \\{"type":"object","properties":{"task_id":{"type":"integer"},"user_ids":{"type":"array","items":{"type":"integer"},"description":"List of user IDs to assign"}},"required":["task_id","user_ids"]}
        ,
        .handler = handleBulkAssignTask,
    },
    .{
        .name = "vikunja_get_task_labels",
        .description = "List all labels on a task",
        .input_schema =
        \\{"type":"object","properties":{"task_id":{"type":"integer"}},"required":["task_id"]}
        ,
        .handler = handleGetTaskLabels,
    },
    .{
        .name = "vikunja_bulk_update_task_labels",
        .description = "Replace all labels on a task with the given set of label IDs",
        .input_schema =
        \\{"type":"object","properties":{"task_id":{"type":"integer"},"label_ids":{"type":"array","items":{"type":"integer"},"description":"List of label IDs to set on the task"}},"required":["task_id","label_ids"]}
        ,
        .handler = handleBulkUpdateTaskLabels,
    },
    .{
        .name = "vikunja_list_attachments",
        .description = "List all attachments on a task",
        .input_schema =
        \\{"type":"object","properties":{"task_id":{"type":"integer"}},"required":["task_id"]}
        ,
        .handler = handleListAttachments,
    },
    .{
        .name = "vikunja_get_attachment",
        .description = "Get metadata for a single attachment on a task (does not download the file)",
        .input_schema =
        \\{"type":"object","properties":{"task_id":{"type":"integer"},"attachment_id":{"type":"integer"}},"required":["task_id","attachment_id"]}
        ,
        .handler = handleGetAttachment,
    },
    .{
        .name = "vikunja_delete_attachment",
        .description = "Delete an attachment from a task",
        .input_schema =
        \\{"type":"object","properties":{"task_id":{"type":"integer"},"attachment_id":{"type":"integer"}},"required":["task_id","attachment_id"]}
        ,
        .handler = handleDeleteAttachment,
    },
};

// ============================================================================
// Handlers
// ============================================================================

fn handleCountTasks(arena: std.mem.Allocator, client: *Client, params: json.Value) ![]const u8 {
    const project_id = intParam(params, "project_id");
    const filter = strParam(params, "filter");
    const n = if (project_id) |pid|
        try countTasks(arena, client, try combineProjectFilter(arena, pid, filter))
    else
        try countTasks(arena, client, filter);
    return std.fmt.allocPrint(arena, "{}", .{n});
}

fn handleListTasks(arena: std.mem.Allocator, client: *Client, params: json.Value) ![]const u8 {
    const project_id = intParam(params, "project_id");
    const filter = strParam(params, "filter");
    if (project_id) |pid| {
        return listTasks(arena, client, try combineProjectFilter(arena, pid, filter));
    }
    return listTasks(arena, client, filter);
}

fn handleGetTask(arena: std.mem.Allocator, client: *Client, params: json.Value) ![]const u8 {
    const id = intParam(params, "id") orelse return error.MissingParam;
    return getTask(arena, client, id);
}

fn handleCreateTask(arena: std.mem.Allocator, client: *Client, params: json.Value) ![]const u8 {
    const title = strParam(params, "title") orelse return error.MissingParam;
    const project_id = intParam(params, "project_id") orelse return error.MissingParam;
    const req: TaskCreate = .{
        .title = title,
        .project_id = project_id,
        .description = strParam(params, "description"),
        .priority = if (intParam(params, "priority")) |p| @intCast(p) else null,
        .due_date = strParam(params, "due_date"),
        .bucket_id = intParam(params, "bucket_id"),
    };
    return createTask(arena, client, req);
}

fn handleUpdateTask(arena: std.mem.Allocator, client: *Client, params: json.Value) ![]const u8 {
    const id = intParam(params, "id") orelse return error.MissingParam;
    const req: TaskUpdate = .{
        .title = strParam(params, "title"),
        .description = strParam(params, "description"),
        .done = boolParam(params, "done"),
        .is_favorite = boolParam(params, "is_favorite"),
        .priority = if (intParam(params, "priority")) |p| @intCast(p) else null,
        .due_date = strParam(params, "due_date"),
        .start_date = strParam(params, "start_date"),
        .end_date = strParam(params, "end_date"),
        .bucket_id = intParam(params, "bucket_id"),
        .position = params_mod.floatParam(params, "position"),
        .percent_done = params_mod.floatParam(params, "percent_done"),
    };
    return updateTask(arena, client, id, req);
}

fn handleDeleteTask(arena: std.mem.Allocator, client: *Client, params: json.Value) ![]const u8 {
    const id = intParam(params, "id") orelse return error.MissingParam;
    try deleteTask(arena, client, id);
    return arena.dupe(u8, "true");
}

fn handleCompleteTask(arena: std.mem.Allocator, client: *Client, params: json.Value) ![]const u8 {
    const id = intParam(params, "id") orelse return error.MissingParam;
    return completeTask(arena, client, id);
}

fn handleAddComment(arena: std.mem.Allocator, client: *Client, params: json.Value) ![]const u8 {
    const task_id = intParam(params, "task_id") orelse return error.MissingParam;
    const comment = strParam(params, "comment") orelse return error.MissingParam;
    return addComment(arena, client, task_id, comment);
}

fn handleListComments(arena: std.mem.Allocator, client: *Client, params: json.Value) ![]const u8 {
    const task_id = intParam(params, "task_id") orelse return error.MissingParam;
    return listComments(arena, client, task_id);
}

fn handleListAssignees(arena: std.mem.Allocator, client: *Client, params: json.Value) ![]const u8 {
    const task_id = intParam(params, "task_id") orelse return error.MissingParam;
    return listAssignees(arena, client, task_id);
}

fn handleAssignTask(arena: std.mem.Allocator, client: *Client, params: json.Value) ![]const u8 {
    const task_id = intParam(params, "task_id") orelse return error.MissingParam;
    const user_id = intParam(params, "user_id") orelse return error.MissingParam;
    return assignTask(arena, client, task_id, user_id);
}

fn handleUnassignTask(arena: std.mem.Allocator, client: *Client, params: json.Value) ![]const u8 {
    const task_id = intParam(params, "task_id") orelse return error.MissingParam;
    const user_id = intParam(params, "user_id") orelse return error.MissingParam;
    try unassignTask(arena, client, task_id, user_id);
    return arena.dupe(u8, "true");
}

fn handleCreateRelation(arena: std.mem.Allocator, client: *Client, params: json.Value) ![]const u8 {
    const task_id = intParam(params, "task_id") orelse return error.MissingParam;
    const other_task_id = intParam(params, "other_task_id") orelse return error.MissingParam;
    const kind_str = strParam(params, "relation_kind") orelse return error.MissingParam;
    const kind = relationKindFromString(kind_str) orelse return error.InvalidParam;
    return createRelation(arena, client, task_id, other_task_id, kind);
}

fn handleDeleteRelation(arena: std.mem.Allocator, client: *Client, params: json.Value) ![]const u8 {
    const task_id = intParam(params, "task_id") orelse return error.MissingParam;
    const other_task_id = intParam(params, "other_task_id") orelse return error.MissingParam;
    const kind_str = strParam(params, "relation_kind") orelse return error.MissingParam;
    const kind = relationKindFromString(kind_str) orelse return error.InvalidParam;
    try deleteRelation(arena, client, task_id, other_task_id, kind);
    return arena.dupe(u8, "true");
}

fn handleMoveTaskToBucket(arena: std.mem.Allocator, client: *Client, params: json.Value) ![]const u8 {
    const project_id = intParam(params, "project_id") orelse return error.MissingParam;
    const view_id = intParam(params, "view_id") orelse return error.MissingParam;
    const bucket_id = intParam(params, "bucket_id") orelse return error.MissingParam;
    const task_id = intParam(params, "task_id") orelse return error.MissingParam;
    const project_view_id = intParam(params, "project_view_id") orelse return error.MissingParam;
    return moveTaskToBucket(arena, client, project_id, view_id, bucket_id, task_id, project_view_id);
}

fn handleListBucketTasks(arena: std.mem.Allocator, client: *Client, params: json.Value) ![]const u8 {
    const project_id = intParam(params, "project_id") orelse return error.MissingParam;
    const view_id = intParam(params, "view_id") orelse return error.MissingParam;
    const bucket_id = intParam(params, "bucket_id") orelse return error.MissingParam;
    return listBucketTasks(arena, client, project_id, view_id, bucket_id);
}

fn handleGetComment(arena: std.mem.Allocator, client: *Client, params: json.Value) ![]const u8 {
    const task_id = intParam(params, "task_id") orelse return error.MissingParam;
    const comment_id = intParam(params, "comment_id") orelse return error.MissingParam;
    return getComment(arena, client, task_id, comment_id);
}

fn handleEditComment(arena: std.mem.Allocator, client: *Client, params: json.Value) ![]const u8 {
    const task_id = intParam(params, "task_id") orelse return error.MissingParam;
    const comment_id = intParam(params, "comment_id") orelse return error.MissingParam;
    const comment = strParam(params, "comment") orelse return error.MissingParam;
    return editComment(arena, client, task_id, comment_id, comment);
}

fn handleDeleteComment(arena: std.mem.Allocator, client: *Client, params: json.Value) ![]const u8 {
    const task_id = intParam(params, "task_id") orelse return error.MissingParam;
    const comment_id = intParam(params, "comment_id") orelse return error.MissingParam;
    try deleteComment(arena, client, task_id, comment_id);
    return arena.dupe(u8, "true");
}

fn handleMarkTaskRead(arena: std.mem.Allocator, client: *Client, params: json.Value) ![]const u8 {
    const task_id = intParam(params, "task_id") orelse return error.MissingParam;
    try markTaskRead(arena, client, task_id);
    return arena.dupe(u8, "true");
}

fn handleDuplicateTask(arena: std.mem.Allocator, client: *Client, params: json.Value) ![]const u8 {
    const task_id = intParam(params, "task_id") orelse return error.MissingParam;
    return duplicateTask(arena, client, task_id);
}

fn handleUpdateTaskPosition(arena: std.mem.Allocator, client: *Client, params: json.Value) ![]const u8 {
    const task_id = intParam(params, "task_id") orelse return error.MissingParam;
    const project_view_id = intParam(params, "project_view_id") orelse return error.MissingParam;
    const position = params_mod.floatParam(params, "position") orelse return error.MissingParam;
    return updateTaskPosition(arena, client, task_id, project_view_id, position);
}

fn handleBulkUpdateTasks(arena: std.mem.Allocator, client: *Client, params: json.Value) ![]const u8 {
    // The `tasks` field is a JSON array. LLM clients pass it as either an
    // array of objects or a JSON-encoded string. We accept both forms.
    const tasks_field = params.object.get("tasks") orelse return error.MissingParam;
    const body = switch (tasks_field) {
        .string => |s| try arena.dupe(u8, s),
        .array => |arr| try std.json.Stringify.valueAlloc(arena, arr.items, .{}),
        else => return error.InvalidParam,
    };
    return bulkUpdateTasks(arena, client, body);
}

fn handleBulkAssignTask(arena: std.mem.Allocator, client: *Client, params: json.Value) ![]const u8 {
    const task_id = intParam(params, "task_id") orelse return error.MissingParam;
    const user_ids = (try intArrayParam(arena, params, "user_ids")) orelse return error.MissingParam;
    return bulkAssignTask(arena, client, task_id, user_ids);
}

fn handleGetTaskLabels(arena: std.mem.Allocator, client: *Client, params: json.Value) ![]const u8 {
    const task_id = intParam(params, "task_id") orelse return error.MissingParam;
    return getTaskLabels(arena, client, task_id);
}

fn handleBulkUpdateTaskLabels(arena: std.mem.Allocator, client: *Client, params: json.Value) ![]const u8 {
    const task_id = intParam(params, "task_id") orelse return error.MissingParam;
    const label_ids = (try intArrayParam(arena, params, "label_ids")) orelse return error.MissingParam;
    return bulkUpdateTaskLabels(arena, client, task_id, label_ids);
}

fn handleListAttachments(arena: std.mem.Allocator, client: *Client, params: json.Value) ![]const u8 {
    const task_id = intParam(params, "task_id") orelse return error.MissingParam;
    return listAttachments(arena, client, task_id);
}

fn handleGetAttachment(arena: std.mem.Allocator, client: *Client, params: json.Value) ![]const u8 {
    const task_id = intParam(params, "task_id") orelse return error.MissingParam;
    const attachment_id = intParam(params, "attachment_id") orelse return error.MissingParam;
    return getAttachment(arena, client, task_id, attachment_id);
}

fn handleDeleteAttachment(arena: std.mem.Allocator, client: *Client, params: json.Value) ![]const u8 {
    const task_id = intParam(params, "task_id") orelse return error.MissingParam;
    const attachment_id = intParam(params, "attachment_id") orelse return error.MissingParam;
    try deleteAttachment(arena, client, task_id, attachment_id);
    return arena.dupe(u8, "true");
}

fn relationKindFromString(s: []const u8) ?RelationKind {
    inline for (@typeInfo(RelationKind).@"enum".fields) |f| {
        if (std.mem.eql(u8, s, f.name)) return @enumFromInt(f.value);
    }
    return null;
}

// ============================================================================
// Tests
// ============================================================================

test "TaskCreate serializes correctly" {
    const allocator = std.testing.allocator;
    const task: TaskCreate = .{
        .title = "Test task",
        .project_id = 1,
        .priority = 3,
    };

    const json_str = try std.json.Stringify.valueAlloc(allocator, task, .{});
    defer allocator.free(json_str);

    try std.testing.expect(std.mem.indexOf(u8, json_str, "Test task") != null);
    try std.testing.expect(std.mem.indexOf(u8, json_str, "\"project_id\":1") != null);
}

test "Priority enum values" {
    try std.testing.expectEqual(@as(i32, 0), @intFromEnum(Priority.unset));
    try std.testing.expectEqual(@as(i32, 1), @intFromEnum(Priority.low));
    try std.testing.expectEqual(@as(i32, 5), @intFromEnum(Priority.critical));
}

test "RelationKind enum tags" {
    try std.testing.expectEqualStrings("subtask", @tagName(RelationKind.subtask));
    try std.testing.expectEqualStrings("blocking", @tagName(RelationKind.blocking));
}

test "TaskCreate with bucket_id serializes correctly" {
    const allocator = std.testing.allocator;
    const task: TaskCreate = .{
        .title = "Task in Doing",
        .project_id = 4,
        .bucket_id = 11,
    };

    const json_str = try std.json.Stringify.valueAlloc(allocator, task, .{});
    defer allocator.free(json_str);

    try std.testing.expect(std.mem.indexOf(u8, json_str, "Task in Doing") != null);
    try std.testing.expect(std.mem.indexOf(u8, json_str, "\"project_id\":4") != null);
    try std.testing.expect(std.mem.indexOf(u8, json_str, "\"bucket_id\":11") != null);
}

test "TaskCreate without bucket_id includes null" {
    const allocator = std.testing.allocator;
    const task: TaskCreate = .{
        .title = "Task without bucket",
        .project_id = 1,
    };

    const json_str = try std.json.Stringify.valueAlloc(allocator, task, .{});
    defer allocator.free(json_str);

    // Zig serializes optional nulls as "field":null
    try std.testing.expect(std.mem.indexOf(u8, json_str, "\"bucket_id\":null") != null);
}

test "TaskBucket serializes correctly" {
    const allocator = std.testing.allocator;
    const tb: TaskBucket = .{
        .task_id = 453,
        .project_view_id = 16,
    };

    const json_str = try std.json.Stringify.valueAlloc(allocator, tb, .{});
    defer allocator.free(json_str);

    try std.testing.expect(std.mem.indexOf(u8, json_str, "\"task_id\":453") != null);
    try std.testing.expect(std.mem.indexOf(u8, json_str, "\"project_view_id\":16") != null);
}

test "vikunja_move_task_to_bucket tool exists in tools list" {
    var found = false;
    for (tools) |tool| {
        if (std.mem.eql(u8, tool.name, "vikunja_move_task_to_bucket")) {
            found = true;
            // Verify it requires all necessary parameters
            try std.testing.expect(std.mem.indexOf(u8, tool.input_schema, "project_id") != null);
            try std.testing.expect(std.mem.indexOf(u8, tool.input_schema, "view_id") != null);
            try std.testing.expect(std.mem.indexOf(u8, tool.input_schema, "bucket_id") != null);
            try std.testing.expect(std.mem.indexOf(u8, tool.input_schema, "task_id") != null);
            try std.testing.expect(std.mem.indexOf(u8, tool.input_schema, "project_view_id") != null);
            break;
        }
    }
    try std.testing.expect(found);
}

test "vikunja_create_task tool has bucket_id parameter" {
    for (tools) |tool| {
        if (std.mem.eql(u8, tool.name, "vikunja_create_task")) {
            try std.testing.expect(std.mem.indexOf(u8, tool.input_schema, "bucket_id") != null);
            return;
        }
    }
    return error.TestUnexpectedResult;
}

test "vikunja_list_bucket_tasks tool exists with correct schema" {
    var found = false;
    for (tools) |tool| {
        if (std.mem.eql(u8, tool.name, "vikunja_list_bucket_tasks")) {
            found = true;
            try std.testing.expect(std.mem.indexOf(u8, tool.input_schema, "project_id") != null);
            try std.testing.expect(std.mem.indexOf(u8, tool.input_schema, "view_id") != null);
            try std.testing.expect(std.mem.indexOf(u8, tool.input_schema, "bucket_id") != null);
            break;
        }
    }
    try std.testing.expect(found);
}

test "countJsonArray: counts array items correctly with nested objects and braces in strings" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    const aa = arena.allocator();

    // Two items, each with a string containing `{}` (used to fool brace-counting).
    const body =
        \\[{"id":1,"description":"use {} for placeholder"},{"id":2,"description":"end {}"}]
    ;
    try std.testing.expectEqual(@as(usize, 2), try countJsonArray(aa, body));

    // Nested object in one item, no string braces.
    try std.testing.expectEqual(@as(usize, 1), try countJsonArray(aa,
        \\[{"id":1,"meta":{"k":"v"}}]
    ));

    // Empty array.
    try std.testing.expectEqual(@as(usize, 0), try countJsonArray(aa, "[]"));

    // Whitespace and CRLF.
    try std.testing.expectEqual(@as(usize, 3), try countJsonArray(aa, "  [ {\"a\":1},\r\n{\"a\":2},\n{\"a\":3} ]\n"));

    // Malformed → 0 (don't crash).
    try std.testing.expectEqual(@as(usize, 0), try countJsonArray(aa, "{not an array}"));
    try std.testing.expectEqual(@as(usize, 0), try countJsonArray(aa, ""));
}

test "jsonArrayInner: returns body without outer brackets" {
    try std.testing.expectEqualStrings(
        \\{"id":1},{"id":2}
    , jsonArrayInner(
        \\[{"id":1},{"id":2}]
    ));
    try std.testing.expectEqualStrings("", jsonArrayInner("[]"));
    try std.testing.expectEqualStrings("", jsonArrayInner(""));
    try std.testing.expectEqualStrings("", jsonArrayInner("not an array"));
}

test "extractBucketTasks: returns the right bucket's task list" {
    // Simulate the kanban view endpoint response
    const response =
        \\[{"id":12,"title":"To-Do","count":3,"tasks":[{"id":1},{"id":2},{"id":3}]},
        \\{"id":13,"title":"Doing","count":2,"tasks":[{"id":4},{"id":5}]},
        \\{"id":14,"title":"Done","count":8,"tasks":[{"id":6},{"id":7},{"id":8},{"id":9}]}]
    ;

    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    const aa = arena.allocator();

    const doing = try extractBucketTasks(aa, response, 13);
    defer aa.free(doing);
    const doing_parsed = try std.json.parseFromSlice(json.Value, aa, doing, .{});
    try std.testing.expectEqual(@as(usize, 2), doing_parsed.value.array.items.len);
    const first_task_id = switch (doing_parsed.value.array.items[0]) {
        .object => |o| switch (o.get("id").?) {
            .integer => |i| i,
            else => return error.TestUnexpectedResult,
        },
        else => return error.TestUnexpectedResult,
    };
    try std.testing.expectEqual(@as(i64, 4), first_task_id);

    const todo = try extractBucketTasks(aa, response, 12);
    defer aa.free(todo);
    try std.testing.expectEqual(@as(usize, 3), (try std.json.parseFromSlice(json.Value, aa, todo, .{})).value.array.items.len);

    // Missing bucket → error.BucketNotFound
    try std.testing.expectError(error.BucketNotFound, extractBucketTasks(aa, response, 999));
}

test "extractBucketTasks: handles empty tasks array" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    const aa = arena.allocator();

    const out = try extractBucketTasks(aa,
        \\[{"id":1,"title":"empty","tasks":[]}]
    , 1);
    defer aa.free(out);
    try std.testing.expectEqualStrings("[]", out);
}
