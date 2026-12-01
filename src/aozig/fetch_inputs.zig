const std = @import("std");
const Io = std.Io;
const aoc_http = @import("aoc_http.zig");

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

    const token = try aoc_http.readToken(io, gpa, token_path);
    defer gpa.free(token);

    const url = try std.fmt.allocPrint(gpa, "https://adventofcode.com/{d}/day/{d}/input", .{ year, day });
    defer gpa.free(url);

    const resp = try aoc_http.request(io, gpa, token, url, null);
    defer gpa.free(resp.body);
    if (resp.status.class() != .success) {
        std.log.err("failed to download day {d} of {d}: {t}", .{ day, year, resp.status });
        std.process.exit(1);
    }

    // Only write the file once the download succeeded, so a failed fetch is retried.
    try cwd.writeFile(io, .{ .sub_path = output_path, .data = resp.body });
}

fn usageError(msg: []const u8) !void {
    std.log.err("input fetcher usage: fetch_inputs <year> <day> <output_path> [token_path]", .{});
    std.log.err("{s}", .{msg});
    return error.InvalidArgs;
}
