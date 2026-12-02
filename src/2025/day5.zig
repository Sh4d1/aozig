const std = @import("std");
const aozig = @import("aozig");
const Range = aozig.range.Range(usize);

pub var alloc: std.mem.Allocator = std.heap.page_allocator;

const Input = struct {
    ranges: []Range,
    available: []usize,
};

const T = Input;

inline fn parseUsize(input: []const u8, i: *usize) usize {
    var v: usize = 0;
    while (i.* < input.len) {
        const d = input[i.*] -% '0';
        if (d > 9) break;
        v = v * 10 + d;
        i.* += 1;
    }
    return v;
}

pub fn parse(input: []const u8) !T {
    var ranges: std.ArrayList(Range) = .empty;
    var i: usize = 0;
    while (i < input.len) {
        if (input[i] == '\n') {
            i += 1;
            break;
        }
        if (input[i] == '\r') {
            i += 1;
            continue;
        }
        const start = parseUsize(input, &i);
        if (i >= input.len or input[i] != '-') return error.InvalidInput;
        i += 1;
        const end = parseUsize(input, &i);
        if (i < input.len and input[i] == '\r') i += 1;
        if (i < input.len and input[i] == '\n') i += 1;
        try ranges.append(alloc, .{ .start = start, .end = end });
    }

    var available: std.ArrayList(usize) = .empty;
    while (i < input.len) {
        if (input[i] == '\n' or input[i] == '\r') {
            i += 1;
            continue;
        }
        try available.append(alloc, parseUsize(input, &i));
        if (i < input.len and input[i] == '\r') i += 1;
        if (i < input.len and input[i] == '\n') i += 1;
    }

    // Sort and merge ranges once so solve1 can binary search and solve2 is a linear sum.
    const items = ranges.items;
    std.mem.sortUnstable(Range, items, {}, struct {
        fn less(_: void, a: Range, b: Range) bool {
            return a.start < b.start;
        }
    }.less);

    var merged_len: usize = 0;
    if (items.len > 0) {
        var cur = items[0];
        for (items[1..]) |next| {
            if (next.start <= cur.end + 1) {
                if (next.end > cur.end) cur.end = next.end;
            } else {
                items[merged_len] = cur;
                merged_len += 1;
                cur = next;
            }
        }
        items[merged_len] = cur;
        merged_len += 1;
    }

    return .{
        .ranges = items[0..merged_len],
        .available = try available.toOwnedSlice(alloc),
    };
}

pub fn solve1(input: T) !usize {
    const ranges = input.ranges;
    var res: usize = 0;
    for (input.available) |a| {
        // Binary search for the first range with end >= a.
        var lo: usize = 0;
        var hi: usize = ranges.len;
        while (lo < hi) {
            const mid = lo + (hi - lo) / 2;
            if (ranges[mid].end < a) {
                lo = mid + 1;
            } else {
                hi = mid;
            }
        }
        if (lo < ranges.len and a >= ranges[lo].start) {
            res += 1;
        }
    }
    return res;
}

pub fn solve2(input: T) !u64 {
    var res: u64 = 0;
    for (input.ranges) |r| {
        res += r.len();
    }
    return res;
}

test "example" {
    const input =
        \\3-5
        \\10-14
        \\16-20
        \\12-18
        \\
        \\1
        \\5
        \\8
        \\11
        \\17
        \\32
    ;
    const parsed = try parse(input);
    try std.testing.expectEqual(@as(usize, 3), try solve1(parsed));
    try std.testing.expectEqual(@as(u64, 14), try solve2(parsed));
}
