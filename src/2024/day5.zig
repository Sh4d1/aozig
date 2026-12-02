const std = @import("std");
const aozig = @import("aozig");

pub var alloc: std.mem.Allocator = std.heap.page_allocator;

pub const Input = struct {
    after: [100]u128,
    pages: []u8,
    lens: []u16,
};

inline fn parseU8(input: []const u8, i: *usize) !u8 {
    var v: u16 = 0;
    while (i.* < input.len) {
        const d = input[i.*] -% '0';
        if (d > 9) break;
        v = v * 10 + d;
        i.* += 1;
    }
    if (v >= 100) return error.InvalidInput;
    return @intCast(v);
}

pub fn parse(input: []const u8) !Input {
    var after: [100]u128 = @splat(0);
    var i: usize = 0;

    // Fast path for 2-digit rules "XX|YY\n" (6 bytes)
    while (i + 6 <= input.len and input[i + 2] == '|' and input[i + 5] == '\n') {
        const a0 = input[i] -% '0';
        const a1 = input[i + 1] -% '0';
        const b0 = input[i + 3] -% '0';
        const b1 = input[i + 4] -% '0';
        if (a0 > 9 or a1 > 9 or b0 > 9 or b1 > 9) break;
        const a: usize = @as(usize, a0) * 10 + a1;
        const b: u7 = @intCast(@as(usize, b0) * 10 + b1);
        after[a] |= @as(u128, 1) << b;
        i += 6;
    }

    // General rules parser until blank line
    while (i < input.len) {
        if (input[i] == '\n') {
            i += 1;
            break;
        }
        if (input[i] == '\r') {
            i += 1;
            if (i < input.len and input[i] == '\n') i += 1;
            break;
        }
        const a = try parseU8(input, &i);
        if (i >= input.len or input[i] != '|') return error.InvalidInput;
        i += 1;
        const b = try parseU8(input, &i);
        after[a] |= @as(u128, 1) << @intCast(b);
        if (i < input.len and input[i] == '\r') i += 1;
        if (i < input.len and input[i] == '\n') i += 1;
    }

    const pages = try alloc.alloc(u8, input.len - i + 1);
    const lens = try alloc.alloc(u16, (input.len - i) / 2 + 2);
    var n_pages: usize = 0;
    var n_updates: usize = 0;

    // Fast path for 2-digit comma/newline-separated updates "XX,YY,...,ZZ\n"
    var start: usize = 0;
    while (i + 3 <= input.len) {
        const d0 = input[i] -% '0';
        const d1 = input[i + 1] -% '0';
        const sep = input[i + 2];
        if (d0 > 9 or d1 > 9 or (sep != ',' and sep != '\n')) break;
        pages[n_pages] = d0 * 10 + d1;
        n_pages += 1;
        const is_nl: usize = @intFromBool(sep == '\n');
        lens[n_updates] = @intCast(n_pages - start);
        n_updates += is_nl;
        if (is_nl != 0) start = n_pages;
        i += 3;
    }

    while (i < input.len) {
        if (input[i] == '\n' or input[i] == '\r') {
            if (n_pages > start) {
                lens[n_updates] = @intCast(n_pages - start);
                n_updates += 1;
                start = n_pages;
            }
            i += 1;
            continue;
        }
        while (i < input.len) {
            const p = try parseU8(input, &i);
            pages[n_pages] = p;
            n_pages += 1;
            if (i < input.len and input[i] == ',') {
                i += 1;
                continue;
            }
            if (i < input.len and input[i] == '\r') i += 1;
            if (i < input.len and input[i] == '\n') i += 1;
            break;
        }
        lens[n_updates] = @intCast(n_pages - start);
        n_updates += 1;
        start = n_pages;
    }

    return .{
        .after = after,
        .pages = pages[0..n_pages],
        .lens = lens[0..n_updates],
    };
}

pub fn solve1(parsed: Input) u64 {
    var sum: u64 = 0;
    var off: usize = 0;
    for (parsed.lens) |len| {
        const u = parsed.pages[off..][0..len];
        off += len;
        var seen: u128 = 0;
        var ok = true;
        for (u) |p| {
            if ((parsed.after[p] & seen) != 0) {
                ok = false;
                break;
            }
            seen |= @as(u128, 1) << @intCast(p);
        }
        if (ok) sum += u[len / 2];
    }
    return sum;
}

pub fn solve2(parsed: Input) u64 {
    var sum: u64 = 0;
    var off: usize = 0;
    for (parsed.lens) |len| {
        const u = parsed.pages[off..][0..len];
        off += len;
        var seen: u128 = 0;
        var ok = true;
        for (u) |p| {
            if ((parsed.after[p] & seen) != 0) ok = false;
            seen |= @as(u128, 1) << @intCast(p);
        }
        if (!ok) {
            const target = len / 2;
            for (u) |p| {
                if (@popCount(parsed.after[p] & seen) == target) {
                    sum += p;
                    break;
                }
            }
        }
    }
    return sum;
}

test "example" {
    const input =
        \\47|53
        \\97|13
        \\97|61
        \\97|47
        \\75|29
        \\61|13
        \\75|53
        \\29|13
        \\97|29
        \\53|29
        \\61|53
        \\97|53
        \\61|29
        \\47|13
        \\75|47
        \\97|75
        \\47|61
        \\75|61
        \\47|29
        \\75|13
        \\53|13
        \\
        \\75,47,61,53,29
        \\97,61,53,29,13
        \\75,29,13
        \\75,97,47,61,53
        \\61,13,29
        \\97,13,75,29,47
    ;
    const parsed = try parse(input);
    try std.testing.expectEqual(@as(u64, 143), solve1(parsed));
    try std.testing.expectEqual(@as(u64, 123), solve2(parsed));
}
