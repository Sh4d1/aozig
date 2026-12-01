//! Checks a day's answers against adventofcode.com: parts already solved are
//! compared with the accepted answer, the first unsolved part is submitted.
const std = @import("std");
const Io = std.Io;
const aoc_http = @import("aoc_http.zig");

pub fn main(init: std.process.Init) !void {
    const io = init.io;
    const gpa = init.gpa;
    const arena = init.arena.allocator();
    const args = try init.minimal.args.toSlice(arena);

    if (args.len < 4) {
        std.log.err("usage: submit <year> <day> <answers_file> [token_path]", .{});
        return error.InvalidArgs;
    }
    const year = try std.fmt.parseInt(u16, args[1], 10);
    const day = try std.fmt.parseInt(u8, args[2], 10);
    const token_path = if (args.len > 4) args[4] else ".token";

    // One answer per line, as printed by the runtime's `answers` command.
    const answers_text = try Io.Dir.cwd().readFileAlloc(io, args[3], arena, .limited(4096));
    var answers: [2][]const u8 = .{ "", "" };
    var lines = std.mem.splitScalar(u8, answers_text, '\n');
    for (&answers) |*a| a.* = std.mem.trim(u8, lines.next() orelse "", " \t\r");

    const token = try aoc_http.readToken(io, gpa, token_path);
    defer gpa.free(token);

    const day_url = try std.fmt.allocPrint(arena, "https://adventofcode.com/{d}/day/{d}", .{ year, day });
    const page = try aoc_http.request(io, gpa, token, day_url, null);
    defer gpa.free(page.body);
    if (page.status.class() != .success) {
        std.log.err("failed to load {s}: {t}", .{ day_url, page.status });
        std.process.exit(1);
    }

    // Answers AoC already accepted, in part order.
    var accepted: std.ArrayList([]const u8) = .empty;
    const marker = "Your puzzle answer was <code>";
    var rest = page.body;
    while (std.mem.indexOf(u8, rest, marker)) |i| {
        rest = rest[i + marker.len ..];
        const end = std.mem.indexOf(u8, rest, "</code>") orelse break;
        try accepted.append(arena, rest[0..end]);
        rest = rest[end..];
    }

    var ok = true;
    for (answers, 1..) |answer, part| {
        if (part <= accepted.items.len) {
            const expected = accepted.items[part - 1];
            if (std.mem.eql(u8, answer, expected)) {
                std.debug.print("day{d} part {d}: {s} ✓ (already accepted)\n", .{ day, part, answer });
            } else {
                std.debug.print("day{d} part {d}: {s} ✗ (accepted answer is {s})\n", .{ day, part, answer, expected });
                ok = false;
            }
            continue;
        }

        if (answer.len == 0 or std.mem.eql(u8, answer, "0")) {
            std.debug.print("day{d} part {d}: not submitting '{s}'\n", .{ day, part, answer });
            break;
        }

        std.debug.print("day{d} part {d}: submitting {s}\n", .{ day, part, answer });
        var form: Io.Writer.Allocating = .init(arena);
        try form.writer.print("level={d}&answer=", .{part});
        try std.Uri.Component.percentEncode(&form.writer, answer, isUnreserved);
        const answer_url = try std.fmt.allocPrint(arena, "{s}/answer", .{day_url});
        const resp = try aoc_http.request(io, gpa, token, answer_url, form.written());
        defer gpa.free(resp.body);

        const message = try articleText(arena, resp.body);
        std.debug.print("{s}\n", .{message});
        if (resp.status.class() != .success or std.mem.indexOf(u8, message, "That's the right answer") == null) {
            ok = false;
        }
        // The next part only unlocks once this one is accepted: one submission per run.
        break;
    }

    if (!ok) std.process.exit(1);
}

fn isUnreserved(c: u8) bool {
    return std.ascii.isAlphanumeric(c) or c == '-' or c == '.' or c == '_' or c == '~';
}

/// The text of the page's first <article>, without tags and with whitespace collapsed
fn articleText(arena: std.mem.Allocator, html: []const u8) ![]const u8 {
    const start = std.mem.indexOf(u8, html, "<article>") orelse return html;
    const end = std.mem.indexOfPos(u8, html, start, "</article>") orelse html.len;
    const inner = html[start + "<article>".len .. end];

    var out: std.ArrayList(u8) = .empty;
    var in_tag = false;
    var space = false;
    for (inner, 0..) |c, i| {
        if (c == '<') {
            in_tag = true;
            // Keep paragraphs apart.
            const tag = inner[i + 1 ..];
            if (std.mem.startsWith(u8, tag, "p>") or std.mem.startsWith(u8, tag, "/p>")) space = out.items.len > 0;
        } else if (c == '>') {
            in_tag = false;
        } else if (!in_tag) {
            if (std.ascii.isWhitespace(c)) {
                space = out.items.len > 0;
            } else {
                if (space) try out.append(arena, ' ');
                space = false;
                try out.append(arena, c);
            }
        }
    }
    return out.items;
}

test articleText {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const html = "<main>\n<article><p>That's the <em>right</em> answer!</p><p>You have\n completed Day 1!</p></article></main>";
    try std.testing.expectEqualStrings(
        "That's the right answer! You have completed Day 1!",
        try articleText(arena.allocator(), html),
    );
}
