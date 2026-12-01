//! Shared helpers for the tools that talk to adventofcode.com
const std = @import("std");
const Io = std.Io;

const user_agent = "github.com/Sh4d1/aozig";

/// Read the session cookie from `path`, or exit with a hint if it's missing.
pub fn readToken(io: Io, gpa: std.mem.Allocator, path: []const u8) ![]u8 {
    const buf = Io.Dir.cwd().readFileAlloc(io, path, gpa, .limited(256)) catch |err| {
        std.log.err("Failed to read token file '{s}': {t}", .{ path, err });
        std.log.err("Create a .token file containing your Advent of Code session cookie in the project root.", .{});
        std.process.exit(1);
    };
    const token = std.mem.trim(u8, buf, " \t\r\n");
    const owned = try gpa.dupe(u8, token);
    gpa.free(buf);
    return owned;
}

pub const Response = struct {
    status: std.http.Status,
    body: []u8,
};

/// Send an authenticated request; a non-null `form` is sent as a POST form body.
pub fn request(io: Io, gpa: std.mem.Allocator, token: []const u8, url: []const u8, form: ?[]const u8) !Response {
    var client: std.http.Client = .{ .allocator = gpa, .io = io };
    defer client.deinit();

    const cookie = try std.fmt.allocPrint(gpa, "session={s}", .{token});
    defer gpa.free(cookie);

    var body: Io.Writer.Allocating = .init(gpa);
    errdefer body.deinit();

    const resp = try client.fetch(.{
        .method = if (form != null) .POST else .GET,
        .location = .{ .url = url },
        .payload = form,
        .headers = .{
            .user_agent = .{ .override = user_agent },
            .content_type = if (form != null) .{ .override = "application/x-www-form-urlencoded" } else .default,
        },
        .extra_headers = &.{.{ .name = "cookie", .value = cookie }},
        .response_writer = &body.writer,
    });
    return .{ .status = resp.status, .body = try body.toOwnedSlice() };
}
