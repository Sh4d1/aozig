const std = @import("std");
const aozig = @import("aozig");

pub var alloc: std.mem.Allocator = std.heap.page_allocator;

const Graph = struct {
    neighbors: [][4]u32,
    deg: []u8,
    num_nodes: usize,
    max_id: u32,

    inline fn addEdge(self: *Graph, u: u32, v: u32) void {
        self.addHalf(u, v);
        self.addHalf(v, u);
    }

    inline fn addHalf(self: *Graph, u: u32, v: u32) void {
        const d = self.deg[u];
        if (d == 0) {
            self.num_nodes += 1;
            self.neighbors[u][0] = v;
            self.deg[u] = 1;
            return;
        }
        const nbs = &self.neighbors[u];
        for (nbs[0..d]) |n| {
            if (n == v) return;
        }
        nbs[d] = v;
        self.deg[u] = d + 1;
    }

    fn ensureCap(self: *Graph, needed: usize) !void {
        if (needed < self.deg.len) return;
        var new_cap = self.deg.len * 2;
        while (new_cap <= needed) new_cap *= 2;
        const new_deg = try alloc.alloc(u8, new_cap);
        @memcpy(new_deg[0..self.deg.len], self.deg);
        @memset(new_deg[self.deg.len..], 0);
        const new_nb = try alloc.alloc([4]u32, new_cap);
        @memcpy(new_nb[0..self.neighbors.len], self.neighbors);
        self.deg = new_deg;
        self.neighbors = new_nb;
    }
};

const T = Graph;

pub fn parse(input: []const u8) !T {
    const init_cap = @max(@as(usize, 64), input.len / 8);
    const deg = try alloc.alloc(u8, init_cap);
    @memset(deg, 0);
    const neighbors = try alloc.alloc([4]u32, init_cap);

    var g = Graph{
        .neighbors = neighbors,
        .deg = deg,
        .num_nodes = 0,
        .max_id = 0,
    };

    var i: usize = 0;
    const len = input.len;
    while (i < len) {
        // Skip non-digits (whitespace/newlines)
        while (i < len and (input[i] < '0' or input[i] > '9')) : (i += 1) {}
        if (i >= len) break;

        // Parse u
        var u: u32 = 0;
        while (i < len and input[i] >= '0' and input[i] <= '9') : (i += 1) {
            u = u * 10 + (input[i] - '0');
        }
        if (u > g.max_id) {
            g.max_id = u;
            if (u >= g.deg.len) try g.ensureCap(u);
        }

        // Expect '-'
        if (i >= len or input[i] != '-') return error.InvalidInput;
        i += 1;

        // Parse comma-separated neighbors on this line
        while (i < len) {
            var v: u32 = 0;
            while (i < len and input[i] >= '0' and input[i] <= '9') : (i += 1) {
                v = v * 10 + (input[i] - '0');
            }
            if (v > g.max_id) {
                g.max_id = v;
                if (v >= g.deg.len) try g.ensureCap(v);
            }
            g.addEdge(u, v);

            if (i < len and input[i] == ',') {
                i += 1;
            } else {
                break;
            }
        }
    }

    return g;
}

const BitSet = struct {
    words: []u64,

    fn init(num_bits: usize) !BitSet {
        const nwords = (num_bits + 63) / 64;
        const words = try alloc.alloc(u64, nwords);
        @memset(words, 0);
        return .{ .words = words };
    }

    inline fn isSet(self: BitSet, idx: u32) bool {
        return (self.words[idx >> 6] & (@as(u64, 1) << @intCast(idx & 63))) != 0;
    }

    inline fn set(self: BitSet, idx: u32) void {
        self.words[idx >> 6] |= (@as(u64, 1) << @intCast(idx & 63));
    }
};

fn findCorner(g: Graph) !u32 {
    for (g.deg[0 .. g.max_id + 1], 0..) |d, id| {
        if (d == 2) return @intCast(id);
    }
    return error.NoCorner;
}

pub fn solve1(g: T) !usize {
    const n: usize = std.math.sqrt(g.num_nodes);
    if (n * n != g.num_nodes) return error.NonSquare;
    const half = n / 2;

    const corner = try findCorner(g);
    const visited = try BitSet.init(g.max_id + 1);
    defer alloc.free(visited.words);
    const row_buf = try alloc.alloc(u32, n);
    defer alloc.free(row_buf);

    // Row 0
    row_buf[0] = corner;
    visited.set(corner);
    row_buf[1] = g.neighbors[corner][0];
    visited.set(row_buf[1]);
    for (2..n) |c| {
        const prev = row_buf[c - 1];
        const d = g.deg[prev];
        var next: u32 = 0;
        for (g.neighbors[prev][0..d]) |nb| {
            if (!visited.isSet(nb) and g.deg[nb] <= 3) {
                next = nb;
                break;
            }
        }
        row_buf[c] = next;
        visited.set(next);
    }

    // Advance rows 1..half; on row `half`, stop at column `half`.
    for (1..half + 1) |r| {
        const col_limit = if (r == half) half + 1 else n;
        for (0..col_limit) |c| {
            const above = row_buf[c];
            const d = g.deg[above];
            var cur: u32 = 0;
            for (g.neighbors[above][0..d]) |nb| {
                if (!visited.isSet(nb)) {
                    cur = nb;
                    break;
                }
            }
            row_buf[c] = cur;
            visited.set(cur);
        }
    }

    return row_buf[half];
}

const Point = struct {
    x: i64,
    y: i64,
};

fn solve2WithAnchors(g: T, a1: Point, a2: Point, a3: Point, target_id: u32) ![]const u8 {
    const n: usize = std.math.sqrt(g.num_nodes);
    if (n * n != g.num_nodes) return error.NonSquare;

    const corner = try findCorner(g);
    const visited = try BitSet.init(g.max_id + 1);
    defer alloc.free(visited.words);
    const row_buf = try alloc.alloc(u32, n);
    defer alloc.free(row_buf);

    var p1: Point = undefined;
    var p2: Point = undefined;
    var p3: Point = undefined;
    var pt: Point = undefined;
    var found_mask: u4 = 0;

    const record = struct {
        inline fn call(
            id: u32,
            r: usize,
            c: usize,
            target: u32,
            rp1: *Point,
            rp2: *Point,
            rp3: *Point,
            rpt: *Point,
            mask: *u4,
        ) void {
            if (id == 1) {
                rp1.* = .{ .x = @intCast(r), .y = @intCast(c) };
                mask.* |= 1;
            } else if (id == 2) {
                rp2.* = .{ .x = @intCast(r), .y = @intCast(c) };
                mask.* |= 2;
            } else if (id == 3) {
                rp3.* = .{ .x = @intCast(r), .y = @intCast(c) };
                mask.* |= 4;
            } else if (id == target) {
                rpt.* = .{ .x = @intCast(r), .y = @intCast(c) };
                mask.* |= 8;
            }
        }
    }.call;

    // Row 0
    row_buf[0] = corner;
    visited.set(corner);
    record(corner, 0, 0, target_id, &p1, &p2, &p3, &pt, &found_mask);

    row_buf[1] = g.neighbors[corner][0];
    visited.set(row_buf[1]);
    record(row_buf[1], 0, 1, target_id, &p1, &p2, &p3, &pt, &found_mask);

    for (2..n) |c| {
        const prev = row_buf[c - 1];
        const d = g.deg[prev];
        var next: u32 = 0;
        for (g.neighbors[prev][0..d]) |nb| {
            if (!visited.isSet(nb) and g.deg[nb] <= 3) {
                next = nb;
                break;
            }
        }
        row_buf[c] = next;
        visited.set(next);
        record(next, 0, c, target_id, &p1, &p2, &p3, &pt, &found_mask);
    }

    // Subsequent rows; stop early as soon as all 4 points are located.
    outer: for (1..n) |r| {
        if (found_mask == 0b1111) break;
        for (0..n) |c| {
            const above = row_buf[c];
            const d = g.deg[above];
            var cur: u32 = 0;
            for (g.neighbors[above][0..d]) |nb| {
                if (!visited.isSet(nb)) {
                    cur = nb;
                    break;
                }
            }
            row_buf[c] = cur;
            visited.set(cur);
            record(cur, r, c, target_id, &p1, &p2, &p3, &pt, &found_mask);
            if (found_mask == 0b1111) break :outer;
        }
    }

    if (found_mask != 0b1111) return error.NotFound;

    const u_r = p2.x - p1.x;
    const u_c = p2.y - p1.y;
    const v_r = p3.x - p1.x;
    const v_c = p3.y - p1.y;

    const det = u_r * v_c - u_c * v_r;
    if (det == 0) return error.CollinearAnchors;

    const ux = a2.x - a1.x;
    const uy = a2.y - a1.y;
    const vx = a3.x - a1.x;
    const vy = a3.y - a1.y;

    const m00_num = ux * v_c - vx * u_c;
    const m01_num = -ux * v_r + vx * u_r;
    const m10_num = uy * v_c - vy * u_c;
    const m11_num = -uy * v_r + vy * u_r;

    const dr = pt.x - p1.x;
    const dc = pt.y - p1.y;

    const tx = a1.x + @divExact(m00_num * dr + m01_num * dc, det);
    const ty = a1.y + @divExact(m10_num * dr + m11_num * dc, det);

    return std.fmt.allocPrint(alloc, "{d},{d}", .{ tx, ty });
}

pub fn solve2(g: T) ![]const u8 {
    return solve2WithAnchors(
        g,
        .{ .x = 47, .y = 30 },
        .{ .x = 29, .y = 59 },
        .{ .x = 56, .y = 35 },
        2026,
    );
}

test "example" {
    const input =
        \\7-8
        \\6-9,8
        \\1-4,6
        \\5-7,6,2
        \\9-2,4
        \\3-1
        \\8-3
    ;
    const parsed = try parse(input);
    try std.testing.expectEqual(@as(usize, 6), try solve1(parsed));
    const p2 = try solve2WithAnchors(
        parsed,
        .{ .x = 11, .y = 20 },
        .{ .x = 10, .y = 22 },
        .{ .x = 12, .y = 20 },
        7,
    );
    try std.testing.expectEqualStrings("12,22", p2);
}
