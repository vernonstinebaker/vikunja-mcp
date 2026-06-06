const std = @import("std");
const mcp = @import("mcp");

pub const projects = @import("projects");
pub const tasks = @import("tasks");
pub const labels = @import("labels");
pub const teams = @import("teams");
pub const webhooks = @import("webhooks");
pub const misc = @import("misc");

/// Re-export common types
pub const Project = projects.Project;
pub const Task = tasks.Task;
pub const Label = labels.Label;
pub const Team = teams.Team;
pub const Webhook = webhooks.Webhook;
pub const Share = webhooks.Share;

/// Aggregate all MCP tools from all endpoint modules
pub const all_tools: []const mcp.Server.Tool = &(projects.tools ++ tasks.tools ++ labels.tools ++ teams.tools ++ webhooks.tools ++ misc.tools);

// ============================================================================
// Tests
// ============================================================================

test "all_tools is not empty" {
    try std.testing.expect(all_tools.len > 0);
}

fn findTool(name: []const u8) ?mcp.Server.Tool {
    for (all_tools) |tool| {
        if (std.mem.eql(u8, tool.name, name)) return tool;
    }
    return null;
}

fn toolHasField(tool: mcp.Server.Tool, field: []const u8) bool {
    return std.mem.indexOf(u8, tool.input_schema, field) != null;
}

// Completeness check: every tool in `all_tools` must:
//   - Have a non-empty name
//   - Have a non-empty description
//   - Have a name prefixed with `vikunja_`
//   - Have a unique name
//   - Have a non-empty input_schema
//   - Have a non-null handler
//   - Have an input_schema that is valid JSON (parseable)
test "all tools: well-formed and unique" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    const aa = arena.allocator();

    var name_set: std.StringHashMap(void) = .init(aa);
    defer name_set.deinit();

    try std.testing.expect(all_tools.len >= 20);

    for (all_tools) |tool| {
        try std.testing.expect(tool.name.len > 0);
        try std.testing.expect(std.mem.startsWith(u8, tool.name, "vikunja_"));
        try std.testing.expect(tool.description.len > 10); // meaningful, not a stub
        try std.testing.expect(tool.input_schema.len > 0);

        // handler must be set
        const handler_addr: usize = @intFromPtr(tool.handler);
        try std.testing.expect(handler_addr != 0);

        // name must be unique
        const gop = try name_set.getOrPut(tool.name);
        try std.testing.expect(!gop.found_existing);

        // schema must be parseable as JSON
        const parsed = std.json.parseFromSlice(std.json.Value, aa, tool.input_schema, .{}) catch |err| {
            std.debug.print("Tool {s} has invalid JSON schema: {any}\n", .{ tool.name, err });
            return err;
        };
        defer parsed.deinit();
        try std.testing.expect(parsed.value == .object);
    }
}

test "vikunja_move_task_to_bucket tool exists with correct schema" {
    const tool = findTool("vikunja_move_task_to_bucket") orelse return error.TestUnexpectedResult;
    try std.testing.expect(toolHasField(tool, "project_id"));
    try std.testing.expect(toolHasField(tool, "view_id"));
    try std.testing.expect(toolHasField(tool, "bucket_id"));
    try std.testing.expect(toolHasField(tool, "task_id"));
    try std.testing.expect(toolHasField(tool, "project_view_id"));
}

test "vikunja_create_task tool has bucket_id parameter" {
    const tool = findTool("vikunja_create_task") orelse return error.TestUnexpectedResult;
    try std.testing.expect(toolHasField(tool, "bucket_id"));
    try std.testing.expect(toolHasField(tool, "title"));
    try std.testing.expect(toolHasField(tool, "project_id"));
}

test "all expected task tools exist" {
    const expected = [_][]const u8{
        "vikunja_list_tasks",
        "vikunja_count_tasks",
        "vikunja_get_task",
        "vikunja_create_task",
        "vikunja_update_task",
        "vikunja_delete_task",
        "vikunja_complete_task",
        "vikunja_add_comment",
        "vikunja_list_comments",
        "vikunja_get_comment",
        "vikunja_edit_comment",
        "vikunja_delete_comment",
        "vikunja_mark_task_read",
        "vikunja_duplicate_task",
        "vikunja_update_task_position",
        "vikunja_bulk_update_tasks",
        "vikunja_bulk_assign_task",
        "vikunja_list_assignees",
        "vikunja_assign_task",
        "vikunja_unassign_task",
        "vikunja_create_relation",
        "vikunja_delete_relation",
        "vikunja_move_task_to_bucket",
        "vikunja_list_bucket_tasks",
        "vikunja_get_task_labels",
        "vikunja_bulk_update_task_labels",
        "vikunja_list_attachments",
        "vikunja_get_attachment",
        "vikunja_delete_attachment",
    };
    for (expected) |name| {
        if (findTool(name) == null) return error.TestUnexpectedResult;
    }
}

test "all expected project tools exist" {
    const expected = [_][]const u8{
        "vikunja_list_projects",
        "vikunja_get_project",
        "vikunja_create_project",
        "vikunja_update_project",
        "vikunja_delete_project",
        "vikunja_duplicate_project",
        "vikunja_list_views",
        "vikunja_get_view",
        "vikunja_create_view",
        "vikunja_update_view",
        "vikunja_delete_view",
        "vikunja_list_buckets",
        "vikunja_create_bucket",
        "vikunja_update_bucket",
        "vikunja_delete_bucket",
        "vikunja_list_view_tasks",
        "vikunja_describe_project",
        "vikunja_list_project_shares",
        "vikunja_create_project_share",
        "vikunja_list_project_users",
        "vikunja_add_project_user",
        "vikunja_update_project_user",
        "vikunja_remove_project_user",
        "vikunja_list_project_teams",
        "vikunja_add_project_team",
        "vikunja_update_project_team",
        "vikunja_remove_project_team",
    };
    for (expected) |name| {
        if (findTool(name) == null) return error.TestUnexpectedResult;
    }
}

test "all expected label tools exist" {
    const expected = [_][]const u8{
        "vikunja_list_labels",
        "vikunja_get_label",
        "vikunja_create_label",
        "vikunja_update_label",
        "vikunja_delete_label",
        "vikunja_add_label_to_task",
        "vikunja_list_filters",
        "vikunja_get_filter",
        "vikunja_create_filter",
        "vikunja_delete_filter",
    };
    for (expected) |name| {
        if (findTool(name) == null) return error.TestUnexpectedResult;
    }
}

test "all expected team tools exist" {
    const expected = [_][]const u8{
        "vikunja_list_teams",
        "vikunja_create_team",
        "vikunja_get_team",
        "vikunja_delete_team",
        "vikunja_list_team_members",
        "vikunja_add_team_member",
    };
    for (expected) |name| {
        if (findTool(name) == null) return error.TestUnexpectedResult;
    }
}

test "all expected webhook tools exist" {
    const expected = [_][]const u8{
        "vikunja_list_webhooks",
        "vikunja_create_webhook",
        "vikunja_update_webhook",
        "vikunja_delete_webhook",
        "vikunja_list_webhook_events",
        "vikunja_list_shares",
        "vikunja_create_share",
        "vikunja_delete_share",
        "vikunja_get_current_user",
    };
    for (expected) |name| {
        if (findTool(name) == null) return error.TestUnexpectedResult;
    }
}

test "all expected misc tools exist" {
    const expected = [_][]const u8{
        "vikunja_get_info",
        "vikunja_list_users",
        "vikunja_list_tokens",
        "vikunja_create_token",
        "vikunja_delete_token",
    };
    for (expected) |name| {
        if (findTool(name) == null) return error.TestUnexpectedResult;
    }
}
