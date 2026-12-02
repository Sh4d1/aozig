const std = @import("std");

pub var alloc: std.mem.Allocator = std.heap.page_allocator;

const AcRow = [5]u16;

const Slice = struct {
    off: u32,
    len: u16,
};

const Input = struct {
    ac_next: []AcRow,
    ac_mask: []u8,
    max_pat_len: usize,
    // Fallback trie data only if max_pat_len > 8
    design_buf: []u8,
    designs: []Slice,
};

const T = Input;

const char_map: [256]u8 = blk: {
    var m: [256]u8 = @splat(255);
    m['w'] = 0;
    m['u'] = 1;
    m['b'] = 2;
    m['r'] = 3;
    m['g'] = 4;
    break :blk m;
};

pub fn parse(input: []const u8) !T {
    const nl_pos = std.mem.indexOfScalar(u8, input, '\n') orelse input.len;
    const line1 = input[0..nl_pos];

    const max_nodes = line1.len + 2;
    const ac_next_mem = try alloc.alloc(AcRow, max_nodes);
    const ac_mask_mem = try alloc.alloc(u8, max_nodes);
    var n_nodes: usize = 1;
    ac_next_mem[0] = .{ 0, 0, 0, 0, 0 };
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
        const c = char_map[ch];
        if (c >= 5) return error.InvalidInput;
        pat_len += 1;
        if (ac_next_mem[cur][c] == 0) {
            const next_idx: u16 = @intCast(n_nodes);
            ac_next_mem[next_idx] = .{ 0, 0, 0, 0, 0 };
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
    for (0..5) |c| {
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
        for (0..5) |c| {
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

    // Parse & encode designs
    const rest = if (nl_pos < input.len) input[nl_pos + 1 ..] else input[input.len..];
    const design_buf = try alloc.alloc(u8, rest.len);
    const designs = try alloc.alloc(Slice, rest.len / 4 + 2);
    var d_buf_len: usize = 0;
    var n_designs: usize = 0;

    var i: usize = 0;
    while (i < rest.len) {
        const ch = rest[i];
        if (ch == '\n' or ch == '\r') {
            i += 1;
            continue;
        }
        const end = std.mem.indexOfScalarPos(u8, rest, i, '\n') orelse rest.len;
        var line_end = end;
        if (line_end > i and rest[line_end - 1] == '\r') line_end -= 1;
        const d_start = d_buf_len;
        const line = rest[i..line_end];
        for (line) |b| {
            const c = char_map[b];
            if (c >= 5) return error.InvalidInput;
            design_buf[d_buf_len] = c;
            d_buf_len += 1;
        }
        designs[n_designs] = .{ .off = @intCast(d_start), .len = @intCast(d_buf_len - d_start) };
        n_designs += 1;
        i = end + 1;
    }

    return .{
        .ac_next = ac_next,
        .ac_mask = ac_mask,
        .max_pat_len = max_pat_len,
        .design_buf = design_buf[0..d_buf_len],
        .designs = designs[0..n_designs],
    };
}

pub fn solve1(p: T) !usize {
    const ac_next = p.ac_next;
    const ac_mask = p.ac_mask;
    var count: usize = 0;

    var idx: usize = 0;
    while (idx + 4 <= p.designs.len) : (idx += 4) {
        const ds0 = p.designs[idx];
        const ds1 = p.designs[idx + 1];
        const ds2 = p.designs[idx + 2];
        const ds3 = p.designs[idx + 3];
        const d0 = p.design_buf[ds0.off .. ds0.off + ds0.len];
        const d1 = p.design_buf[ds1.off .. ds1.off + ds1.len];
        const d2 = p.design_buf[ds2.off .. ds2.off + ds2.len];
        const d3 = p.design_buf[ds3.off .. ds3.off + ds3.len];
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
            s0 = ac_next[s0][d0[j]];
            s1 = ac_next[s1][d1[j]];
            s2 = ac_next[s2][d2[j]];
            s3 = ac_next[s3][d3[j]];
            dp0 = (dp0 << 1) | @intFromBool((dp0 & ac_mask[s0]) != 0);
            dp1 = (dp1 << 1) | @intFromBool((dp1 & ac_mask[s1]) != 0);
            dp2 = (dp2 << 1) | @intFromBool((dp2 & ac_mask[s2]) != 0);
            dp3 = (dp3 << 1) | @intFromBool((dp3 & ac_mask[s3]) != 0);
        }
        for (d0[min_len..]) |c| {
            s0 = ac_next[s0][c];
            dp0 = (dp0 << 1) | @intFromBool((dp0 & ac_mask[s0]) != 0);
        }
        for (d1[min_len..]) |c| {
            s1 = ac_next[s1][c];
            dp1 = (dp1 << 1) | @intFromBool((dp1 & ac_mask[s1]) != 0);
        }
        for (d2[min_len..]) |c| {
            s2 = ac_next[s2][c];
            dp2 = (dp2 << 1) | @intFromBool((dp2 & ac_mask[s2]) != 0);
        }
        for (d3[min_len..]) |c| {
            s3 = ac_next[s3][c];
            dp3 = (dp3 << 1) | @intFromBool((dp3 & ac_mask[s3]) != 0);
        }
        count += (dp0 & 1) + (dp1 & 1) + (dp2 & 1) + (dp3 & 1);
    }

    while (idx < p.designs.len) : (idx += 1) {
        const ds = p.designs[idx];
        const d = p.design_buf[ds.off .. ds.off + ds.len];
        var state: u16 = 0;
        var dp: u8 = 1;
        for (d) |c| {
            state = ac_next[state][c];
            dp = (dp << 1) | @intFromBool((dp & ac_mask[state]) != 0);
        }
        count += dp & 1;
    }

    return count;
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

pub fn solve2(p: T) !u64 {
    const ac_next = p.ac_next;
    const ac_mask = p.ac_mask;
    var total: u64 = 0;

    var idx: usize = 0;
    while (idx + 2 <= p.designs.len) : (idx += 2) {
        const ds0 = p.designs[idx];
        const ds1 = p.designs[idx + 1];
        const d0 = p.design_buf[ds0.off .. ds0.off + ds0.len];
        const d1 = p.design_buf[ds1.off .. ds1.off + ds1.len];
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
            stepWays(ac_next, ac_mask, &s0, d0[j], &a0, &b0, &c0, &d0_v);
            stepWays(ac_next, ac_mask, &s1, d1[j], &a1, &b1, &c1, &d1_v);
        }
        for (d0[min_len..]) |ch| {
            stepWays(ac_next, ac_mask, &s0, ch, &a0, &b0, &c0, &d0_v);
        }
        for (d1[min_len..]) |ch| {
            stepWays(ac_next, ac_mask, &s1, ch, &a1, &b1, &c1, &d1_v);
        }
        total += a0[0] + a1[0];
    }

    while (idx < p.designs.len) : (idx += 1) {
        const ds = p.designs[idx];
        const d = p.design_buf[ds.off .. ds.off + ds.len];
        var s: u16 = 0;
        var a: V2 = .{ 1, 0 };
        var b: V2 = .{ 0, 0 };
        var c_v: V2 = .{ 0, 0 };
        var d_v: V2 = .{ 0, 0 };
        for (d) |ch| {
            stepWays(ac_next, ac_mask, &s, ch, &a, &b, &c_v, &d_v);
        }
        total += a[0];
    }

    return total;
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
