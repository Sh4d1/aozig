const std = @import("std");

pub var alloc: std.mem.Allocator = std.heap.page_allocator;

const Graph = struct {
    adj_bits: [676][11]u64,
    deg: [676]u16,
};

const T = *Graph;

pub fn parse(input: []const u8) !T {
    const g = try alloc.create(Graph);
    @memset(&g.adj_bits, @as([11]u64, @splat(0)));
    @memset(&g.deg, 0);

    var i: usize = 0;
    while (i + 6 <= input.len and input[i + 5] == '\n') : (i += 6) {
        const c1: usize = @as(usize, input[i] - 'a') * 26 + (input[i + 1] - 'a');
        const c2: usize = @as(usize, input[i + 3] - 'a') * 26 + (input[i + 4] - 'a');
        g.adj_bits[c1][c2 >> 6] |= @as(u64, 1) << @intCast(c2 & 63);
        g.adj_bits[c2][c1 >> 6] |= @as(u64, 1) << @intCast(c1 & 63);
        g.deg[c1] += 1;
        g.deg[c2] += 1;
    }

    while (i < input.len) {
        while (i < input.len and (input[i] == '\n' or input[i] == '\r')) : (i += 1) {}
        if (i + 5 > input.len) break;
        const c1: usize = @as(usize, input[i] - 'a') * 26 + (input[i + 1] - 'a');
        const c2: usize = @as(usize, input[i + 3] - 'a') * 26 + (input[i + 4] - 'a');
        i += 5;
        g.adj_bits[c1][c2 >> 6] |= @as(u64, 1) << @intCast(c2 & 63);
        g.adj_bits[c2][c1 >> 6] |= @as(u64, 1) << @intCast(c1 & 63);
        g.deg[c1] += 1;
        g.deg[c2] += 1;
    }

    return g;
}

pub fn solve1(g: T) !u64 {
    const t_start: usize = 19 * 26; // "ta" = 494
    const t_end: usize = 20 * 26; // "ua" = 520
    var count: u64 = 0;

    for (t_start..t_end) |a| {
        if (g.deg[a] < 2) continue;
        var mask = g.adj_bits[a];
        // Exclude t-nodes < a: bits in [t_start .. a)
        // t_start = 494 -> word 7 (bits 448..511), bit 46..63; word 8 (bits 512..575), bit 0..7
        const a_w = a >> 6;
        if (a_w == 7) {
            const lo_keep: u64 = (@as(u64, 1) << 46) - 1;
            const hi_keep: u64 = (~@as(u64, 0)) << @intCast(a & 63);
            mask[7] &= lo_keep | hi_keep;
        } else {
            // a_w == 8: clear bits 46..63 of word 7, and bits 0..(a&63)-1 of word 8
            mask[7] &= (@as(u64, 1) << 46) - 1;
            mask[8] &= (~@as(u64, 0)) << @intCast(a & 63);
        }

        // For each neighbor b in mask, count neighbors c > b also in mask
        var rem = mask;
        for (0..11) |w| {
            var bits = mask[w];
            while (bits != 0) : (bits &= bits - 1) {
                const bit_pos: u6 = @intCast(@ctz(bits));
                const b = w * 64 + bit_pos;
                // Clear b from rem so only c > b remain
                rem[w] &= ~(@as(u64, 1) << bit_pos);
                const b_bits = &g.adj_bits[b];
                var common: u64 = 0;
                for (w..11) |k| {
                    common += @popCount(rem[k] & b_bits[k]);
                }
                count += common;
            }
        }
    }
    return count;
}

fn bronKerbosch64(
    local_adj: *const [64]u64,
    cur_clique: *[64]u16,
    cur_len: usize,
    cand_list: *const [64]u16,
    p_mask_in: u64,
    best_nodes: *[676]u16,
    best_len: *usize,
) void {
    var p_mask = p_mask_in;
    if (p_mask == 0) {
        if (cur_len > best_len.*) {
            best_len.* = cur_len;
            @memcpy(best_nodes[0..cur_len], cur_clique[0..cur_len]);
        }
        return;
    }
    if (cur_len + @popCount(p_mask) <= best_len.*) return;

    var pivot: usize = @ctz(p_mask);
    var max_deg: usize = @popCount(p_mask & local_adj[pivot]);
    var tmp = p_mask & (p_mask - 1);
    while (tmp != 0) : (tmp &= tmp - 1) {
        const u: usize = @ctz(tmp);
        const d = @popCount(p_mask & local_adj[u]);
        if (d > max_deg) {
            max_deg = d;
            pivot = u;
        }
    }

    var branches = p_mask & ~local_adj[pivot];
    while (branches != 0) : (branches &= branches - 1) {
        const u: usize = @ctz(branches);
        const bit = @as(u64, 1) << @intCast(u);
        cur_clique[cur_len] = cand_list[u];
        bronKerbosch64(local_adj, cur_clique, cur_len + 1, cand_list, p_mask & local_adj[u], best_nodes, best_len);
        p_mask &= ~bit;
        if (cur_len + @popCount(p_mask) <= best_len.*) return;
    }
}

fn bronKerboschGeneral(
    g: T,
    cur_clique: *[676]u16,
    cur_len: usize,
    p_in: [11]u64,
    best_nodes: *[676]u16,
    best_len: *usize,
) void {
    var p = p_in;
    var p_count: usize = 0;
    var first_u: usize = 0;
    var found_first = false;
    for (0..11) |w| {
        const cnt = @popCount(p[w]);
        if (cnt > 0 and !found_first) {
            first_u = w * 64 + @ctz(p[w]);
            found_first = true;
        }
        p_count += cnt;
    }
    if (p_count == 0) {
        if (cur_len > best_len.*) {
            best_len.* = cur_len;
            @memcpy(best_nodes[0..cur_len], cur_clique[0..cur_len]);
        }
        return;
    }
    if (cur_len + p_count <= best_len.*) return;

    const pivot = first_u;
    const piv_bits = &g.adj_bits[pivot];
    for (0..11) |w| {
        var b = p[w] & ~piv_bits[w];
        while (b != 0) : (b &= b - 1) {
            const bit_pos: u6 = @intCast(@ctz(b));
            const u = w * 64 + bit_pos;
            var next_p: [11]u64 = undefined;
            const u_bits = &g.adj_bits[u];
            for (0..11) |k| {
                next_p[k] = p[k] & u_bits[k];
            }
            cur_clique[cur_len] = @intCast(u);
            bronKerboschGeneral(g, cur_clique, cur_len + 1, next_p, best_nodes, best_len);
            p[w] &= ~(@as(u64, 1) << bit_pos);
            p_count -= 1;
            if (cur_len + p_count <= best_len.*) return;
        }
    }
}

pub fn solve2(g: T) ![]const u8 {
    var best_nodes: [676]u16 = undefined;
    var best_len: usize = 0;

    for (0..676) |v| {
        if (1 + g.deg[v] <= best_len) continue;

        const w0 = v >> 6;
        const v_bit = @as(u64, 1) << @intCast(v & 63);
        const hi_mask = ((~@as(u64, 0)) << @intCast(v & 63)) ^ v_bit;

        var cand_mask: [11]u64 = @splat(0);
        cand_mask[w0] = g.adj_bits[v][w0] & hi_mask;
        var cand_len: usize = @popCount(cand_mask[w0]);
        for (w0 + 1..11) |w| {
            const word = g.adj_bits[v][w];
            cand_mask[w] = word;
            cand_len += @popCount(word);
        }
        if (1 + cand_len <= best_len) continue;

        var cand_buf: [676]u16 = undefined;
        var ci: usize = 0;
        for (w0..11) |w| {
            var bits = cand_mask[w];
            while (bits != 0) : (bits &= bits - 1) {
                cand_buf[ci] = @intCast(w * 64 + @ctz(bits));
                ci += 1;
            }
        }

        // Degree-in-cand filter: any vertex in a clique of size > best_len
        // must have >= best_len - 1 neighbors inside cand_mask.
        if (best_len >= 2) {
            const need = best_len - 1;
            var filtered_len: usize = 0;
            var filtered_mask: [11]u64 = @splat(0);
            for (0..cand_len) |idx| {
                const u = cand_buf[idx];
                const u_bits = &g.adj_bits[u];
                var d_in: usize = 0;
                for (w0..11) |k| {
                    d_in += @popCount(cand_mask[k] & u_bits[k]);
                }
                if (d_in >= need) {
                    cand_buf[filtered_len] = u;
                    filtered_len += 1;
                    filtered_mask[u >> 6] |= @as(u64, 1) << @intCast(u & 63);
                } else {
                    if (filtered_len + (cand_len - idx - 1) < best_len) {
                        filtered_len = 0;
                        break;
                    }
                }
            }
            if (filtered_len < best_len) continue;
            cand_len = filtered_len;
            cand_mask = filtered_mask;
        }

        if (cand_len <= 64) {
            var local_adj: [64]u64 = @splat(0);
            var cand64: [64]u16 = undefined;
            @memcpy(cand64[0..cand_len], cand_buf[0..cand_len]);
            for (0..cand_len) |i| {
                const u = cand64[i];
                const u_bits = &g.adj_bits[u];
                for (i + 1..cand_len) |j| {
                    const w = cand64[j];
                    if ((u_bits[w >> 6] & (@as(u64, 1) << @intCast(w & 63))) != 0) {
                        local_adj[i] |= @as(u64, 1) << @intCast(j);
                        local_adj[j] |= @as(u64, 1) << @intCast(i);
                    }
                }
            }
            var cur_clique: [64]u16 = undefined;
            cur_clique[0] = @intCast(v);
            const p_mask: u64 = if (cand_len == 64) ~@as(u64, 0) else (@as(u64, 1) << @intCast(cand_len)) - 1;
            bronKerbosch64(&local_adj, &cur_clique, 1, &cand64, p_mask, &best_nodes, &best_len);
        } else {
            var cur_clique: [676]u16 = undefined;
            cur_clique[0] = @intCast(v);
            bronKerboschGeneral(g, &cur_clique, 1, cand_mask, &best_nodes, &best_len);
        }
    }

    std.mem.sortUnstable(u16, best_nodes[0..best_len], {}, std.sort.asc(u16));

    if (best_len == 0) return "";
    const out = try alloc.alloc(u8, best_len * 3 - 1);
    for (best_nodes[0..best_len], 0..) |id, idx| {
        if (idx > 0) out[idx * 3 - 1] = ',';
        out[idx * 3] = @as(u8, @intCast(id / 26)) + 'a';
        out[idx * 3 + 1] = @as(u8, @intCast(id % 26)) + 'a';
    }
    return out;
}

test "example" {
    const input =
        \\kh-tc
        \\qp-kh
        \\de-cg
        \\ka-co
        \\yn-aq
        \\qp-ub
        \\cg-tb
        \\vc-aq
        \\tb-ka
        \\wh-tc
        \\yn-cg
        \\kh-ub
        \\ta-co
        \\de-co
        \\tc-td
        \\tb-wq
        \\wh-td
        \\ta-ka
        \\td-qp
        \\aq-cg
        \\wq-ub
        \\ub-vc
        \\de-ta
        \\wq-aq
        \\wq-vc
        \\wh-yn
        \\ka-de
        \\kh-ta
        \\co-tc
        \\wh-qp
        \\tb-vc
        \\td-yn
    ;
    const parsed = try parse(input);
    try std.testing.expectEqual(@as(u64, 7), try solve1(parsed));
    const p2 = try solve2(parsed);
    try std.testing.expectEqualStrings("co,de,ka,ta", p2);
}
