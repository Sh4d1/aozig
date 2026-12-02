const std = @import("std");
const aozig = @import("aozig");

pub var alloc: std.mem.Allocator = std.heap.page_allocator;

const AcRow = [8]u16;

const Slice = struct {
    off: u32,
    len: u16,
};

const Input = struct {
    ac_next: []AcRow,
    ac_mask: []u8,
    max_pat_len: usize,
    raw: []const u8,
    designs: []Slice,
};

const T = Input;

inline fn mapChar(ch: u8) u8 {
    // w(0x77)->0, g(0x67)->1, u(0x75)->2, b(0x62)->4, r(0x72)->5
    return (ch ^ (ch >> 4)) & 7;
}

const char_valid: [256]bool = blk: {
    var m: [256]bool = @splat(false);
    m['w'] = true;
    m['u'] = true;
    m['b'] = true;
    m['r'] = true;
    m['g'] = true;
    break :blk m;
};

pub fn parse(input: []const u8) !T {
    const nl_pos = std.mem.indexOfScalar(u8, input, '\n') orelse input.len;
    const line1 = input[0..nl_pos];

    const max_nodes = line1.len + 2;
    const ac_next_mem = try alloc.alloc(AcRow, max_nodes);
    const ac_mask_mem = try alloc.alloc(u8, max_nodes);
    var n_nodes: usize = 1;
    ac_next_mem[0] = .{ 0, 0, 0, 0, 0, 0, 0, 0 };
    ac_mask_mem[0] = 0;

    var cur: u16 = 0;
    var pat_len: usize = 0;
    var max_pat_len: usize = 0;
    for (line1) |ch| {
        if (ch == ' ' or ch == '\r') continue;
        if (ch == ',') {
            if (pat_len > 0) {
                if (pat_len <= 8) ac_mask_mem[cur] |= @as(u8, 1) << @intCast(pat_len - 1);
                if (pat_len > max_pat_len) max_pat_len = pat_len;
                pat_len = 0;
                cur = 0;
            }
            continue;
        }
        if (!char_valid[ch]) return error.InvalidInput;
        const c = mapChar(ch);
        pat_len += 1;
        if (ac_next_mem[cur][c] == 0) {
            const next_idx: u16 = @intCast(n_nodes);
            ac_next_mem[next_idx] = .{ 0, 0, 0, 0, 0, 0, 0, 0 };
            ac_mask_mem[next_idx] = 0;
            n_nodes += 1;
            ac_next_mem[cur][c] = next_idx;
            cur = next_idx;
        } else {
            cur = ac_next_mem[cur][c];
        }
    }
    if (pat_len > 0) {
        if (pat_len <= 8) ac_mask_mem[cur] |= @as(u8, 1) << @intCast(pat_len - 1);
        if (pat_len > max_pat_len) max_pat_len = pat_len;
    }

    const ac_next = ac_next_mem[0..n_nodes];
    const ac_mask = ac_mask_mem[0..n_nodes];

    // Build Aho-Corasick failure links & complete DFA transitions
    var stack_fail: [2048]u16 = undefined;
    var stack_q: [2048]u16 = undefined;
    const fail = if (n_nodes <= stack_fail.len) stack_fail[0..n_nodes] else try alloc.alloc(u16, n_nodes);
    const q = if (n_nodes <= stack_q.len) stack_q[0..n_nodes] else try alloc.alloc(u16, n_nodes);

    fail[0] = 0;
    var head: usize = 0;
    var tail: usize = 0;
    const valid_syms = [_]u8{ 0, 1, 2, 4, 5 };
    for (valid_syms) |c| {
        const v = ac_next[0][c];
        if (v != 0) {
            fail[v] = 0;
            q[tail] = v;
            tail += 1;
        }
    }
    while (head < tail) {
        const u = q[head];
        head += 1;
        ac_mask[u] |= ac_mask[fail[u]];
        const fu = fail[u];
        for (valid_syms) |c| {
            const v = ac_next[u][c];
            if (v != 0) {
                fail[v] = ac_next[fu][c];
                q[tail] = v;
                tail += 1;
            } else {
                ac_next[u][c] = ac_next[fu][c];
            }
        }
    }

    // Parse designs using SIMD '\n' scan without copying bytes
    const rest_start = if (nl_pos < input.len) nl_pos + 1 else input.len;
    const rest = input[rest_start..];
    const designs = try alloc.alloc(Slice, rest.len / 4 + 4);
    var n_designs: usize = 0;

    const V32 = @Vector(32, u8);
    const nl_vec: V32 = @splat('\n');
    var line_start: usize = 0;
    var pos: usize = 0;

    while (pos + 32 <= rest.len) : (pos += 32) {
        const chunk: V32 = rest[pos..][0..32].*;
        var mask: u32 = @bitCast(chunk == nl_vec);
        while (mask != 0) {
            const bit = @ctz(mask);
            mask &= mask - 1;
            const end = pos + bit;
            var lend = end;
            if (lend > line_start and rest[lend - 1] == '\r') lend -= 1;
            if (lend > line_start) {
                designs[n_designs] = .{ .off = @intCast(line_start), .len = @intCast(lend - line_start) };
                n_designs += 1;
            }
            line_start = end + 1;
        }
    }
    while (pos < rest.len) : (pos += 1) {
        if (rest[pos] == '\n') {
            var lend = pos;
            if (lend > line_start and rest[lend - 1] == '\r') lend -= 1;
            if (lend > line_start) {
                designs[n_designs] = .{ .off = @intCast(line_start), .len = @intCast(lend - line_start) };
                n_designs += 1;
            }
            line_start = pos + 1;
        }
    }
    if (line_start < rest.len) {
        var lend = rest.len;
        if (lend > line_start and rest[lend - 1] == '\r') lend -= 1;
        if (lend > line_start) {
            designs[n_designs] = .{ .off = @intCast(line_start), .len = @intCast(lend - line_start) };
            n_designs += 1;
        }
    }

    return .{
        .ac_next = ac_next,
        .ac_mask = ac_mask,
        .max_pat_len = max_pat_len,
        .raw = rest,
        .designs = designs[0..n_designs],
    };
}

fn solve1Range(p: T, start: usize, end: usize) usize {
    const ac_next = p.ac_next;
    const ac_mask = p.ac_mask;
    const raw = p.raw;
    var count: usize = 0;

    var idx = start;
    while (idx + 4 <= end) : (idx += 4) {
        const ds0 = p.designs[idx];
        const ds1 = p.designs[idx + 1];
        const ds2 = p.designs[idx + 2];
        const ds3 = p.designs[idx + 3];
        const d0 = raw[ds0.off .. ds0.off + ds0.len];
        const d1 = raw[ds1.off .. ds1.off + ds1.len];
        const d2 = raw[ds2.off .. ds2.off + ds2.len];
        const d3 = raw[ds3.off .. ds3.off + ds3.len];
        const min_len = @min(@min(d0.len, d1.len), @min(d2.len, d3.len));

        var s0: u16 = 0;
        var s1: u16 = 0;
        var s2: u16 = 0;
        var s3: u16 = 0;
        var dp0: u8 = 1;
        var dp1: u8 = 1;
        var dp2: u8 = 1;
        var dp3: u8 = 1;

        for (0..min_len) |j| {
            s0 = ac_next[s0][mapChar(d0[j])];
            s1 = ac_next[s1][mapChar(d1[j])];
            s2 = ac_next[s2][mapChar(d2[j])];
            s3 = ac_next[s3][mapChar(d3[j])];
            dp0 = (dp0 << 1) | @intFromBool((dp0 & ac_mask[s0]) != 0);
            dp1 = (dp1 << 1) | @intFromBool((dp1 & ac_mask[s1]) != 0);
            dp2 = (dp2 << 1) | @intFromBool((dp2 & ac_mask[s2]) != 0);
            dp3 = (dp3 << 1) | @intFromBool((dp3 & ac_mask[s3]) != 0);
        }
        for (d0[min_len..]) |c| {
            s0 = ac_next[s0][mapChar(c)];
            dp0 = (dp0 << 1) | @intFromBool((dp0 & ac_mask[s0]) != 0);
        }
        for (d1[min_len..]) |c| {
            s1 = ac_next[s1][mapChar(c)];
            dp1 = (dp1 << 1) | @intFromBool((dp1 & ac_mask[s1]) != 0);
        }
        for (d2[min_len..]) |c| {
            s2 = ac_next[s2][mapChar(c)];
            dp2 = (dp2 << 1) | @intFromBool((dp2 & ac_mask[s2]) != 0);
        }
        for (d3[min_len..]) |c| {
            s3 = ac_next[s3][mapChar(c)];
            dp3 = (dp3 << 1) | @intFromBool((dp3 & ac_mask[s3]) != 0);
        }
        count += (dp0 & 1) + (dp1 & 1) + (dp2 & 1) + (dp3 & 1);
    }

    while (idx < end) : (idx += 1) {
        const ds = p.designs[idx];
        const d = raw[ds.off .. ds.off + ds.len];
        var state: u16 = 0;
        var dp: u8 = 1;
        for (d) |c| {
            state = ac_next[state][mapChar(c)];
            dp = (dp << 1) | @intFromBool((dp & ac_mask[state]) != 0);
        }
        count += dp & 1;
    }

    return count;
}

pub fn solve1(p: T) !usize {
    const n = p.designs.len;
    if (n < 64) {
        return solve1Range(p, 0, n);
    }
    const Ctx = struct {
        p: T,
        partials: *[aozig.pool.max_workers]usize,
    };
    var partials: [aozig.pool.max_workers]usize = @splat(0);
    const ctx = Ctx{ .p = p, .partials = &partials };
    aozig.pool.runLimited(12, ctx, struct {
        fn work(c: Ctx, tid: usize, nw: usize) void {
            const total = c.p.designs.len;
            const s = (tid * total) / nw;
            const e = ((tid + 1) * total) / nw;
            c.partials[tid] = solve1Range(c.p, s, e);
        }
    }.work);
    var sum: usize = 0;
    for (partials[0..12]) |v| sum += v;
    return sum;
}

const V2 = @Vector(2, u64);

const lut2_lo: [4]V2 = .{
    .{ 0, 0 },
    .{ 0xFFFFFFFFFFFFFFFF, 0 },
    .{ 0, 0xFFFFFFFFFFFFFFFF },
    .{ 0xFFFFFFFFFFFFFFFF, 0xFFFFFFFFFFFFFFFF },
};

inline fn stepWays(
    ac_next: []const AcRow,
    ac_mask: []const u8,
    state: *u16,
    c: u8,
    a: *V2,
    b: *V2,
    c_v: *V2,
    d: *V2,
) void {
    const s = ac_next[state.*][c];
    state.* = s;
    const m = ac_mask[s];
    const sum2 = (a.* & lut2_lo[m & 3]) +%
        (b.* & lut2_lo[(m >> 2) & 3]) +%
        (c_v.* & lut2_lo[(m >> 4) & 3]) +%
        (d.* & lut2_lo[m >> 6]);
    const w = sum2[0] +% sum2[1];
    d.* = @shuffle(u64, c_v.*, d.*, [2]i32{ 1, -1 });
    c_v.* = @shuffle(u64, b.*, c_v.*, [2]i32{ 1, -1 });
    b.* = @shuffle(u64, a.*, b.*, [2]i32{ 1, -1 });
    a.* = V2{ w, a.*[0] };
}

fn solve2Range(p: T, start: usize, end: usize) u64 {
    const ac_next = p.ac_next;
    const ac_mask = p.ac_mask;
    const raw = p.raw;
    var total: u64 = 0;

    var idx = start;
    while (idx + 2 <= end) : (idx += 2) {
        const ds0 = p.designs[idx];
        const ds1 = p.designs[idx + 1];
        const d0 = raw[ds0.off .. ds0.off + ds0.len];
        const d1 = raw[ds1.off .. ds1.off + ds1.len];
        const min_len = @min(d0.len, d1.len);

        var s0: u16 = 0;
        var a0: V2 = .{ 1, 0 };
        var b0: V2 = .{ 0, 0 };
        var c0: V2 = .{ 0, 0 };
        var d0_v: V2 = .{ 0, 0 };

        var s1: u16 = 0;
        var a1: V2 = .{ 1, 0 };
        var b1: V2 = .{ 0, 0 };
        var c1: V2 = .{ 0, 0 };
        var d1_v: V2 = .{ 0, 0 };

        for (0..min_len) |j| {
            stepWays(ac_next, ac_mask, &s0, mapChar(d0[j]), &a0, &b0, &c0, &d0_v);
            stepWays(ac_next, ac_mask, &s1, mapChar(d1[j]), &a1, &b1, &c1, &d1_v);
        }
        for (d0[min_len..]) |ch| {
            stepWays(ac_next, ac_mask, &s0, mapChar(ch), &a0, &b0, &c0, &d0_v);
        }
        for (d1[min_len..]) |ch| {
            stepWays(ac_next, ac_mask, &s1, mapChar(ch), &a1, &b1, &c1, &d1_v);
        }
        total += a0[0] + a1[0];
    }

    while (idx < end) : (idx += 1) {
        const ds = p.designs[idx];
        const d = raw[ds.off .. ds.off + ds.len];
        var s: u16 = 0;
        var a: V2 = .{ 1, 0 };
        var b: V2 = .{ 0, 0 };
        var c_v: V2 = .{ 0, 0 };
        var d_v: V2 = .{ 0, 0 };
        for (d) |ch| {
            stepWays(ac_next, ac_mask, &s, mapChar(ch), &a, &b, &c_v, &d_v);
        }
        total += a[0];
    }

    return total;
}

pub fn solve2(p: T) !u64 {
    const n = p.designs.len;
    if (n < 64) {
        return solve2Range(p, 0, n);
    }
    const Ctx = struct {
        p: T,
        partials: *[aozig.pool.max_workers]u64,
    };
    var partials: [aozig.pool.max_workers]u64 = @splat(0);
    const ctx = Ctx{ .p = p, .partials = &partials };
    aozig.pool.runLimited(12, ctx, struct {
        fn work(c: Ctx, tid: usize, nw: usize) void {
            const total = c.p.designs.len;
            const s = (tid * total) / nw;
            const e = ((tid + 1) * total) / nw;
            c.partials[tid] = solve2Range(c.p, s, e);
        }
    }.work);
    var sum: u64 = 0;
    for (partials[0..12]) |v| sum += v;
    return sum;
}

test "example" {
    const input =
        \\r, wr, b, g, bwu, rb, gb, br
        \\
        \\brwrr
        \\bggr
        \\gbbr
        \\rrbgbr
        \\ubwu
        \\bwurrg
        \\brgr
        \\bbrgwb
    ;
    const parsed = try parse(input);
    try std.testing.expectEqual(@as(usize, 6), try solve1(parsed));
    try std.testing.expectEqual(@as(u64, 16), try solve2(parsed));
}
