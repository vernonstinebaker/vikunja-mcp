const std = @import("std");
const json = std.json;
const testing = std.testing;

/// Shared MCP tool parameter helpers.
///
/// These parse JSON values that the LLM may have encoded in various ways:
///   - "real" JSON:        {"id": 42}
///   - boxed integers:     {"id": "42"}   (some LLMs do this)
///   - boxed booleans:     {"done": "true"}  (we accept and parse)
///
/// Keeping them in one module avoids the historical 5-way duplication across
/// each endpoints/*.zig file.
pub fn intParam(params: json.Value, key: []const u8) ?i64 {
    if (params != .object) return null;
    const val = params.object.get(key) orelse return null;
    return switch (val) {
        .integer => |n| n,
        .float => |f| @intFromFloat(f),
        // Some LLMs (e.g. MiniMax) encode integers as JSON strings.
        .string => |s| std.fmt.parseInt(i64, s, 10) catch null,
        else => null,
    };
}

pub fn strParam(params: json.Value, key: []const u8) ?[]const u8 {
    if (params != .object) return null;
    const val = params.object.get(key) orelse return null;
    return switch (val) {
        .string => |s| s,
        else => null,
    };
}

pub fn boolParam(params: json.Value, key: []const u8) ?bool {
    if (params != .object) return null;
    const val = params.object.get(key) orelse return null;
    return switch (val) {
        .bool => |b| b,
        else => null,
    };
}

pub fn floatParam(params: json.Value, key: []const u8) ?f64 {
    if (params != .object) return null;
    const val = params.object.get(key) orelse return null;
    return switch (val) {
        .float => |f| f,
        .integer => |n| @floatFromInt(n),
        .string => |s| std.fmt.parseFloat(f64, s) catch null,
        else => null,
    };
}

pub fn intParamOr(params: json.Value, key: []const u8, default: i64) i64 {
    return intParam(params, key) orelse default;
}

pub fn strParamOr(params: json.Value, key: []const u8, default: []const u8) []const u8 {
    return strParam(params, key) orelse default;
}

pub fn boolParamOr(params: json.Value, key: []const u8, default: bool) bool {
    return boolParam(params, key) orelse default;
}

/// Returns a caller-owned slice of strings from a JSON array of strings,
/// or null if not present / wrong type. Used for webhook events, label arrays, etc.
pub fn stringArrayParam(arena: std.mem.Allocator, params: json.Value, key: []const u8) !?[]const []const u8 {
    if (params != .object) return null;
    const val = params.object.get(key) orelse return null;
    if (val != .array) return null;

    var list: std.ArrayList([]const u8) = .empty;
    for (val.array.items) |item| {
        if (item == .string) try list.append(arena, item.string);
    }
    if (list.items.len == 0) return null;
    return try list.toOwnedSlice(arena);
}

/// Returns a caller-owned slice of i64s from a JSON array of integers,
/// or null if not present / wrong type. Used for bulk assign, bulk labels, etc.
/// Accepts integer and string-encoded integers (LLMs sometimes do this).
pub fn intArrayParam(arena: std.mem.Allocator, params: json.Value, key: []const u8) !?[]const i64 {
    if (params != .object) return null;
    const val = params.object.get(key) orelse return null;
    if (val != .array) return null;

    var list: std.ArrayList(i64) = .empty;
    for (val.array.items) |item| {
        const n: i64 = switch (item) {
            .integer => |i| i,
            .float => |f| @intFromFloat(f),
            .string => |s| std.fmt.parseInt(i64, s, 10) catch continue,
            else => continue,
        };
        try list.append(arena, n);
    }
    if (list.items.len == 0) return null;
    return try list.toOwnedSlice(arena);
}

// ============================================================================
// Tests
// ============================================================================

test "intParam: integer, float, string-encoded, missing" {
    var arena = std.heap.ArenaAllocator.init(testing.allocator);
    defer arena.deinit();
    const aa = arena.allocator();

    const parsed = try json.parseFromSlice(json.Value, aa,
        \\{"i":42,"f":3.5,"s":"7","x":true,"arr":[1]}
    , .{});
    const p = parsed.value;

    try testing.expectEqual(@as(i64, 42), intParam(p, "i").?);
    try testing.expectEqual(@as(i64, 3), intParam(p, "f").?);
    try testing.expectEqual(@as(i64, 7), intParam(p, "s").?);
    try testing.expect(intParam(p, "missing") == null);
    try testing.expect(intParam(p, "x") == null);
    try testing.expect(intParam(p, "arr") == null);
    try testing.expect(intParam(.null, "i") == null);
}

test "strParam: string, missing, wrong type" {
    var arena = std.heap.ArenaAllocator.init(testing.allocator);
    defer arena.deinit();
    const aa = arena.allocator();

    const parsed = try json.parseFromSlice(json.Value, aa,
        \\{"s":"hi","n":7,"x":null}
    , .{});
    const p = parsed.value;

    try testing.expectEqualStrings("hi", strParam(p, "s").?);
    try testing.expect(strParam(p, "missing") == null);
    try testing.expect(strParam(p, "n") == null);
    try testing.expect(strParam(p, "x") == null);
    try testing.expect(strParam(.null, "s") == null);
}

test "boolParam: bool, missing, wrong type" {
    var arena = std.heap.ArenaAllocator.init(testing.allocator);
    defer arena.deinit();
    const aa = arena.allocator();

    const parsed = try json.parseFromSlice(json.Value, aa,
        \\{"t":true,"f":false,"n":1,"s":"true"}
    , .{});
    const p = parsed.value;

    try testing.expectEqual(true, boolParam(p, "t").?);
    try testing.expectEqual(false, boolParam(p, "f").?);
    try testing.expect(boolParam(p, "missing") == null);
    try testing.expect(boolParam(p, "n") == null);
    try testing.expect(boolParam(p, "s") == null);
}

test "floatParam: float, integer, string-encoded" {
    var arena = std.heap.ArenaAllocator.init(testing.allocator);
    defer arena.deinit();
    const aa = arena.allocator();

    const parsed = try json.parseFromSlice(json.Value, aa,
        \\{"f":1.5,"i":4,"s":"2.25"}
    , .{});
    const p = parsed.value;

    try testing.expectEqual(@as(f64, 1.5), floatParam(p, "f").?);
    try testing.expectEqual(@as(f64, 4.0), floatParam(p, "i").?);
    try testing.expectEqual(@as(f64, 2.25), floatParam(p, "s").?);
    try testing.expect(floatParam(p, "missing") == null);
}

test "intParamOr / strParamOr / boolParamOr return defaults" {
    var arena = std.heap.ArenaAllocator.init(testing.allocator);
    defer arena.deinit();
    const aa = arena.allocator();

    const parsed = try json.parseFromSlice(json.Value, aa, "{\"x\":10}", .{});
    const p = parsed.value;

    try testing.expectEqual(@as(i64, 99), intParamOr(p, "missing", 99));
    try testing.expectEqualStrings("default", strParamOr(p, "missing", "default"));
    try testing.expectEqual(true, boolParamOr(p, "missing", true));
}

test "stringArrayParam: collects strings" {
    var arena = std.heap.ArenaAllocator.init(testing.allocator);
    defer arena.deinit();
    const aa = arena.allocator();

    const parsed = try json.parseFromSlice(json.Value, aa,
        \\{"events":["task.created","task.updated"],"junk":[1,2],"empty":[]}
    , .{});
    const p = parsed.value;

    const events = (try stringArrayParam(aa, p, "events")).?;
    try testing.expectEqual(@as(usize, 2), events.len);
    try testing.expectEqualStrings("task.created", events[0]);
    try testing.expectEqualStrings("task.updated", events[1]);

    try testing.expect(try stringArrayParam(aa, p, "junk") == null);
    try testing.expect(try stringArrayParam(aa, p, "empty") == null);
    try testing.expect(try stringArrayParam(aa, p, "missing") == null);
    try testing.expect((try stringArrayParam(aa, .null, "events")) == null);
}

test "intArrayParam: collects integers, floats, string-encoded" {
    var arena = std.heap.ArenaAllocator.init(testing.allocator);
    defer arena.deinit();
    const aa = arena.allocator();

    const parsed = try json.parseFromSlice(json.Value, aa,
        \\{"ids":[1,2,3.0,"4"],"junk":["a","b"],"empty":[]}
    , .{});
    const p = parsed.value;

    const ids = (try intArrayParam(aa, p, "ids")).?;
    try testing.expectEqual(@as(usize, 4), ids.len);
    try testing.expectEqual(@as(i64, 1), ids[0]);
    try testing.expectEqual(@as(i64, 2), ids[1]);
    try testing.expectEqual(@as(i64, 3), ids[2]);
    try testing.expectEqual(@as(i64, 4), ids[3]);

    // All strings that aren't integers => empty list => null
    try testing.expect(try intArrayParam(aa, p, "junk") == null);
    try testing.expect(try intArrayParam(aa, p, "empty") == null);
    try testing.expect(try intArrayParam(aa, p, "missing") == null);
}
