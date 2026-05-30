const std = @import("std");
const mcp = @import("mcp");

pub const projects = @import("projects");
pub const tasks = @import("tasks");
pub const labels = @import("labels");
pub const teams = @import("teams");
pub const webhooks = @import("webhooks");

/// Re-export common types
pub const Project = projects.Project;
pub const Task = tasks.Task;
pub const Label = labels.Label;
pub const Team = teams.Team;
pub const Webhook = webhooks.Webhook;
pub const Share = webhooks.Share;

/// Aggregate all MCP tools from all endpoint modules
pub const all_tools: []const mcp.Server.Tool = &(projects.tools ++ tasks.tools ++ labels.tools ++ teams.tools ++ webhooks.tools);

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
        "vikunja_list_assignees",
        "vikunja_assign_task",
        "vikunja_unassign_task",
        "vikunja_create_relation",
        "vikunja_delete_relation",
        "vikunja_move_task_to_bucket",
        "vikunja_list_bucket_tasks",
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
        "vikunja_create_view",
        "vikunja_delete_view",
        "vikunja_list_buckets",
        "vikunja_create_bucket",
        "vikunja_delete_bucket",
        "vikunja_list_project_shares",
        "vikunja_create_project_share",
    };
    for (expected) |name| {
        if (findTool(name) == null) return error.TestUnexpectedResult;
    }
}

test "all expected label tools exist" {
    const expected = [_][]const u8{
        "vikunja_list_labels",
        "vikunja_create_label",
        "vikunja_delete_label",
        "vikunja_add_label_to_task",
        "vikunja_list_filters",
        "vikunja_get_filter",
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
        "vikunja_delete_webhook",
        "vikunja_list_shares",
        "vikunja_create_share",
        "vikunja_delete_share",
    };
    for (expected) |name| {
        if (findTool(name) == null) return error.TestUnexpectedResult;
    }
}
