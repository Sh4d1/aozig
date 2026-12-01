const std = @import("std");
const aozig = @import("aozig");

pub var alloc: std.mem.Allocator = std.heap.page_allocator;

const T = []const u64;

pub fn parse(input: []const u8) !T {
    var ids: std.ArrayList(u64) = .empty;
    var it = std.mem.tokenizeAny(u8, input, " \r\n");
    while (it.next()) |line| {
        try ids.append(alloc, try std.fmt.parseInt(u64, line, 10));
    }
    return ids.toOwnedSlice(alloc);
}

const IdCount = struct { id: u64, count: usize };

const Rank = enum { most, least };

/// The `n` most (or least) common IDs, in that order
fn rank(comptime n: usize, comptime order: Rank, ids: T) ![n]IdCount {
    var counts: std.AutoHashMapUnmanaged(u64, usize) = .empty;
    defer counts.deinit(alloc);
    for (ids) |id| {
        const entry = try counts.getOrPutValue(alloc, id, 0);
        entry.value_ptr.* += 1;
    }

    const empty: usize = if (order == .most) 0 else std.math.maxInt(usize);
    var top: [n]IdCount = @splat(.{ .id = 0, .count = empty });
    var it = counts.iterator();
    while (it.next()) |entry| {
        var candidate: IdCount = .{ .id = entry.key_ptr.*, .count = entry.value_ptr.* };
        // Insert into the sorted top list, pushing lower-ranked counts down.
        for (&top) |*slot| {
            const better = switch (order) {
                .most => candidate.count > slot.count,
                .least => candidate.count < slot.count,
            };
            if (better) std.mem.swap(IdCount, slot, &candidate);
        }
    }
    return top;
}

fn product(top: []const IdCount) u64 {
    var p: u64 = 1;
    for (top) |t| p *= t.id;
    return p;
}

pub fn solve1(input: T) !u64 {
    return product(&try rank(3, .most, input));
}

pub fn solve2(input: T) !u64 {
    return product(&try rank(3, .least, input));
}

test "example" {
    const input =
        \\57
        \\57
        \\55
        \\57
        \\76
        \\78
        \\57
        \\45
        \\43
        \\78
        \\43
        \\76
        \\43
        \\78
        \\57
        \\45
        \\57
        \\76
        \\43
        \\43
        \\76
    ;
    alloc = std.testing.allocator;
    const parsed = try parse(input);
    defer alloc.free(parsed);
    try std.testing.expectEqual(@as(u64, 186276), try solve1(parsed));
    try std.testing.expectEqual(@as(u64, 193050), try solve2(parsed));
}
