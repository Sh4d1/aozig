const std = @import("std");

pub var alloc: std.mem.Allocator = std.heap.page_allocator;

const Pos = struct {
    r: i32,
    c: i32,
};

const Input = struct {
    w: i32,
    h: i32,
    groups: [][]Pos,
};

const T = Input;

pub fn parse(input: []const u8) !T {
    var buckets: [128]std.ArrayList(Pos) = @splat(.empty);
    var w: i32 = 0;
    var r: i32 = 0;
    var c: i32 = 0;

    for (input) |ch| {
        if (ch == '\r') continue;
        if (ch == '\n') {
            if (c > 0) {
                if (w == 0) w = c;
                r += 1;
                c = 0;
            }
            continue;
        }
        if (ch != '.' and ch < 128) {
            try buckets[ch].append(alloc, .{ .r = r, .c = c });
        }
        c += 1;
    }
    if (c > 0) {
        if (w == 0) w = c;
        r += 1;
    }

    var groups: std.ArrayList([]Pos) = .empty;
    for (&buckets) |*b| {
        if (b.items.len >= 2) {
            try groups.append(alloc, try b.toOwnedSlice(alloc));
        }
    }

    return .{
        .w = w,
        .h = r,
        .groups = try groups.toOwnedSlice(alloc),
    };
}

pub fn solve1(input: T) !usize {
    const w = input.w;
    const h = input.h;
    if (w <= 64) {
        const rows = try alloc.alloc(u64, @intCast(h));
        @memset(rows, 0);
        for (input.groups) |pts| {
            for (pts, 0..) |a, i| {
                for (pts[i + 1 ..]) |b| {
                    const dr = b.r - a.r;
                    const dc = b.c - a.c;
                    const r1 = a.r - dr;
                    const c1 = a.c - dc;
                    if (r1 >= 0 and r1 < h and c1 >= 0 and c1 < w) {
                        rows[@intCast(r1)] |= @as(u64, 1) << @intCast(c1);
                    }
                    const r2 = b.r + dr;
                    const c2 = b.c + dc;
                    if (r2 >= 0 and r2 < h and c2 >= 0 and c2 < w) {
                        rows[@intCast(r2)] |= @as(u64, 1) << @intCast(c2);
                    }
                }
            }
        }
        var total: usize = 0;
        for (rows) |mask| total += @popCount(mask);
        return total;
    } else {
        const uw: usize = @intCast(w);
        const uh: usize = @intCast(h);
        const seen = try alloc.alloc(u8, uw * uh);
        @memset(seen, 0);
        var total: usize = 0;
        for (input.groups) |pts| {
            for (pts, 0..) |a, i| {
                for (pts[i + 1 ..]) |b| {
                    const dr = b.r - a.r;
                    const dc = b.c - a.c;
                    const r1 = a.r - dr;
                    const c1 = a.c - dc;
                    if (r1 >= 0 and r1 < h and c1 >= 0 and c1 < w) {
                        const idx: usize = @as(usize, @intCast(r1)) * uw + @as(usize, @intCast(c1));
                        if (seen[idx] == 0) {
                            seen[idx] = 1;
                            total += 1;
                        }
                    }
                    const r2 = b.r + dr;
                    const c2 = b.c + dc;
                    if (r2 >= 0 and r2 < h and c2 >= 0 and c2 < w) {
                        const idx: usize = @as(usize, @intCast(r2)) * uw + @as(usize, @intCast(c2));
                        if (seen[idx] == 0) {
                            seen[idx] = 1;
                            total += 1;
                        }
                    }
                }
            }
        }
        return total;
    }
}

pub fn solve2(input: T) !usize {
    const w = input.w;
    const h = input.h;
    if (w <= 64) {
        const rows = try alloc.alloc(u64, @intCast(h));
        @memset(rows, 0);
        for (input.groups) |pts| {
            for (pts, 0..) |a, i| {
                for (pts[i + 1 ..]) |b| {
                    const dr = b.r - a.r;
                    const dc = b.c - a.c;
                    const g: i32 = @intCast(std.math.gcd(@abs(dr), @abs(dc)));
                    const sr = @divExact(dr, g);
                    const sc = @divExact(dc, g);

                    var cr = a.r;
                    var cc = a.c;
                    while (cr >= 0 and cr < h and cc >= 0 and cc < w) {
                        rows[@intCast(cr)] |= @as(u64, 1) << @intCast(cc);
                        cr += sr;
                        cc += sc;
                    }

                    cr = a.r - sr;
                    cc = a.c - sc;
                    while (cr >= 0 and cr < h and cc >= 0 and cc < w) {
                        rows[@intCast(cr)] |= @as(u64, 1) << @intCast(cc);
                        cr -= sr;
                        cc -= sc;
                    }
                }
            }
        }
        var total: usize = 0;
        for (rows) |mask| total += @popCount(mask);
        return total;
    } else {
        const uw: usize = @intCast(w);
        const uh: usize = @intCast(h);
        const seen = try alloc.alloc(u8, uw * uh);
        @memset(seen, 0);
        var total: usize = 0;
        for (input.groups) |pts| {
            for (pts, 0..) |a, i| {
                for (pts[i + 1 ..]) |b| {
                    const dr = b.r - a.r;
                    const dc = b.c - a.c;
                    const g: i32 = @intCast(std.math.gcd(@abs(dr), @abs(dc)));
                    const sr = @divExact(dr, g);
                    const sc = @divExact(dc, g);

                    var cr = a.r;
                    var cc = a.c;
                    while (cr >= 0 and cr < h and cc >= 0 and cc < w) {
                        const idx: usize = @as(usize, @intCast(cr)) * uw + @as(usize, @intCast(cc));
                        if (seen[idx] == 0) {
                            seen[idx] = 1;
                            total += 1;
                        }
                        cr += sr;
                        cc += sc;
                    }

                    cr = a.r - sr;
                    cc = a.c - sc;
                    while (cr >= 0 and cr < h and cc >= 0 and cc < w) {
                        const idx: usize = @as(usize, @intCast(cr)) * uw + @as(usize, @intCast(cc));
                        if (seen[idx] == 0) {
                            seen[idx] = 1;
                            total += 1;
                        }
                        cr -= sr;
                        cc -= sc;
                    }
                }
            }
        }
        return total;
    }
}

test "example" {
    const input =
        \\............
        \\........0...
        \\.....0......
        \\.......0....
        \\....0.......
        \\......A.....
        \\............
        \\............
        \\........A...
        \\.........A..
        \\............
        \\............
    ;
    const parsed = try parse(input);
    try std.testing.expectEqual(@as(usize, 14), try solve1(parsed));
    try std.testing.expectEqual(@as(usize, 34), try solve2(parsed));
}
