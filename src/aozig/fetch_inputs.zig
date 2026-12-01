const std = @import("std");
const Io = std.Io;

pub fn main(init: std.process.Init) !void {
    const io = init.io;
    const gpa = init.gpa;
    const args = try init.minimal.args.toSlice(init.arena.allocator());

    if (args.len < 4) return usageError("missing arguments");
    const year_str = args[1];
    const day_str = args[2];
    const output_path = args[3];
    const token_path = if (args.len > 4) args[4] else ".token";

    const year = std.fmt.parseInt(u16, year_str, 10) catch return usageError("invalid year");
    const day = std.fmt.parseInt(u8, day_str, 10) catch return usageError("invalid day");

    const cwd = Io.Dir.cwd();

    // Inputs never change: only download the ones we don't have yet.
    if (cwd.access(io, output_path, .{})) |_| {
        return;
    } else |err| switch (err) {
        error.FileNotFound => {},
        else => return err,
    }

    const uri_text = try std.fmt.allocPrint(gpa, "https://adventofcode.com/{d}/day/{d}/input", .{ year, day });
    defer gpa.free(uri_text);
    const uri = try std.Uri.parse(uri_text);

    const token_buf = cwd.readFileAlloc(io, token_path, gpa, .limited(256)) catch |err| {
        std.log.err("Failed to read token file '{s}': {t}", .{ token_path, err });
        std.log.err("Create a .token file containing your Advent of Code session cookie in the project root.", .{});
        std.process.exit(1);
    };
    defer gpa.free(token_buf);
    const token = std.mem.trim(u8, token_buf, " \t\r\n");

    var client: std.http.Client = .{ .allocator = gpa, .io = io };
    defer client.deinit();

    const cookie = try std.fmt.allocPrint(gpa, "session={s}", .{token});
    defer gpa.free(cookie);

    var body: Io.Writer.Allocating = .init(gpa);
    defer body.deinit();

    const resp = try client.fetch(.{
        .method = .GET,
        .extra_headers = &.{
            .{ .name = "cookie", .value = cookie },
            .{ .name = "user-agent", .value = "github.com/Sh4d1/aozig" },
        },
        .location = .{ .uri = uri },
        .response_writer = &body.writer,
    });
    if (resp.status.class() != .success) {
        std.log.err("failed to download day {d} of {d}: {t}", .{ day, year, resp.status });
        std.process.exit(1);
    }

    // Only write the file once the download succeeded, so a failed fetch is retried.
    try cwd.writeFile(io, .{ .sub_path = output_path, .data = body.written() });
}

fn usageError(msg: []const u8) !void {
    std.log.err("input fetcher usage: fetch_inputs <year> <day> <output_path> [token_path]", .{});
    std.log.err("{s}", .{msg});
    return error.InvalidArgs;
}
