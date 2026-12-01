const std = @import("std");
const aozig = @import("aozig");

/// IDs are three-digit numbers: count them straight into a table indexed by ID.
const max_id = 1000;
const T = [max_id]u32;

pub fn parse(input: []const u8) !T {
    var counts: T = @splat(0);
    var id: usize = 0;
    var in_number = false;
    for (input) |c| {
        if (c >= '0' and c <= '9') {
            id = id * 10 + (c - '0');
            if (id >= max_id) return error.IdTooLarge;
            in_number = true;
        } else if (in_number) {
            counts[id] += 1;
            id = 0;
            in_number = false;
        }
    }
    if (in_number) counts[id] += 1;
    return counts;
}

const Rank = enum { most, least };

/// Product of the 3 most (or least) common IDs
fn rankProduct(comptime order: Rank, counts: *const T) u64 {
    const IdCount = struct { id: u32, count: u32 };
    const empty: u32 = if (order == .most) 0 else std.math.maxInt(u32);
    var top: [3]IdCount = @splat(.{ .id = 0, .count = empty });
    for (counts, 0..) |count, id| {
        if (count == 0) continue;
        var candidate: IdCount = .{ .id = @intCast(id), .count = count };
        // Insert into the sorted top list, pushing lower-ranked counts down.
        for (&top) |*slot| {
            const better = switch (order) {
                .most => candidate.count > slot.count,
                .least => candidate.count < slot.count,
            };
            if (better) std.mem.swap(IdCount, slot, &candidate);
        }
    }
    var product: u64 = 1;
    for (top) |t| product *= t.id;
    return product;
}

pub fn solve1(counts: T) !u64 {
    return rankProduct(.most, &counts);
}

pub fn solve2(counts: T) !u64 {
    return rankProduct(.least, &counts);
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
    const parsed = try parse(input);
    try std.testing.expectEqual(@as(u64, 186276), try solve1(parsed));
    try std.testing.expectEqual(@as(u64, 193050), try solve2(parsed));
}
