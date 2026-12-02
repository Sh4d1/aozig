const std = @import("std");

pub var alloc: std.mem.Allocator = std.heap.page_allocator;

const Graph = struct {
    n: u16,
    t_start: u16,
    t_end: u16,
    names: []const [2]u8,
    adj_bits: []const [11]u64,
    adj_buf: []const u16,
    adj_off: []const u32,
};

const T = Graph;

inline fn encodeName(a: u8, b: u8) u16 {
    return @as(u16, a - 'a') * 26 + @as(u16, b - 'a');
}

pub fn parse(input: []const u8) !T {
    var raw_edges: std.ArrayList([2]u16) = .empty;
    var present: [676]bool = @splat(false);

    var i: usize = 0;
    while (i < input.len) {
        while (i < input.len and (input[i] == '\n' or input[i] == '\r')) : (i += 1) {}
        if (i + 5 > input.len) break;
        const c1 = encodeName(input[i], input[i + 1]);
        const c2 = encodeName(input[i + 3], input[i + 4]);
        i += 5;
        present[c1] = true;
        present[c2] = true;
        try raw_edges.append(alloc, .{ c1, c2 });
    }

    var code_to_id: [676]u16 = @splat(0);
    var n: u16 = 0;
    var t_start: u16 = 0;
    var t_end: u16 = 0;
    var set_t_start = false;
    var set_t_end = false;

    for (0..676) |c| {
        if (!set_t_start and c >= 19 * 26) {
            t_start = n;
            set_t_start = true;
        }
        if (!set_t_end and c >= 20 * 26) {
            t_end = n;
            set_t_end = true;
        }
        if (present[c]) {
            code_to_id[c] = n;
            n += 1;
        }
    }
    if (!set_t_start) t_start = n;
    if (!set_t_end) t_end = n;

    const names = try alloc.alloc([2]u8, n);
    for (0..676) |c| {
        if (present[c]) {
            names[code_to_id[c]] = .{
                @as(u8, @intCast(c / 26)) + 'a',
                @as(u8, @intCast(c % 26)) + 'a',
            };
        }
    }

    const deg = try alloc.alloc(u32, n);
    @memset(deg, 0);
    for (raw_edges.items) |e| {
        deg[code_to_id[e[0]]] += 1;
        deg[code_to_id[e[1]]] += 1;
    }

    const adj_off = try alloc.alloc(u32, n + 1);
    var total_adj: u32 = 0;
    for (0..n) |u| {
        adj_off[u] = total_adj;
        total_adj += deg[u];
    }
    adj_off[n] = total_adj;

    const adj_buf = try alloc.alloc(u16, total_adj);
    const cur = try alloc.alloc(u32, n);
    @memcpy(cur, adj_off[0..n]);

    const adj_bits = try alloc.alloc([11]u64, n);
    @memset(adj_bits, @as([11]u64, @splat(0)));

    for (raw_edges.items) |e| {
        const u = code_to_id[e[0]];
        const v = code_to_id[e[1]];
        adj_buf[cur[u]] = v;
        cur[u] += 1;
        adj_buf[cur[v]] = u;
        cur[v] += 1;

        adj_bits[u][v >> 6] |= @as(u64, 1) << @intCast(v & 63);
        adj_bits[v][u >> 6] |= @as(u64, 1) << @intCast(u & 63);
    }

    return .{
        .n = n,
        .t_start = t_start,
        .t_end = t_end,
        .names = names,
        .adj_bits = adj_bits,
        .adj_buf = adj_buf,
        .adj_off = adj_off,
    };
}

pub fn solve1(g: T) !u64 {
    var count: u64 = 0;
    for (g.t_start..g.t_end) |a| {
        const nbrs = g.adj_buf[g.adj_off[a]..g.adj_off[a + 1]];
        for (nbrs, 0..) |b, idx1| {
            if (b >= g.t_start and b < a) continue;
            const b_bits = &g.adj_bits[b];
            for (nbrs[idx1 + 1 ..]) |c| {
                if (c >= g.t_start and c < a) continue;
                if ((b_bits[c >> 6] & (@as(u64, 1) << @intCast(c & 63))) != 0) {
                    count += 1;
                }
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

    for (0..g.n) |v| {
        const nbrs = g.adj_buf[g.adj_off[v]..g.adj_off[v + 1]];
        var cand_buf: [676]u16 = undefined;
        var cand_len: usize = 0;
        for (nbrs) |w| {
            if (w > v) {
                cand_buf[cand_len] = w;
                cand_len += 1;
            }
        }
        if (1 + cand_len <= best_len) continue;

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
            var p: [11]u64 = @splat(0);
            for (cand_buf[0..cand_len]) |w| {
                p[w >> 6] |= @as(u64, 1) << @intCast(w & 63);
            }
            var cur_clique: [676]u16 = undefined;
            cur_clique[0] = @intCast(v);
            bronKerboschGeneral(g, &cur_clique, 1, p, &best_nodes, &best_len);
        }
    }

    std.mem.sortUnstable(u16, best_nodes[0..best_len], {}, std.sort.asc(u16));

    if (best_len == 0) return "";
    const out = try alloc.alloc(u8, best_len * 3 - 1);
    for (best_nodes[0..best_len], 0..) |id, idx| {
        if (idx > 0) out[idx * 3 - 1] = ',';
        out[idx * 3] = g.names[id][0];
        out[idx * 3 + 1] = g.names[id][1];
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
