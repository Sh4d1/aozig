const std = @import("std");

pub var alloc: std.mem.Allocator = std.heap.page_allocator;

const INVALID_NODE: u16 = 0xFFFF;
const DEAD_END: u16 = 0xFFFE;
const INF: u32 = std.math.maxInt(u32);

const PackedEdge = packed struct(u64) {
    to: u16,
    in_dir: u8,
    interior: u16,
    cost: u24,
};

const Graph = struct {
    edges: [][4]PackedEdge,
    num_nodes: u16,
    s_node: u16,
    e_node: u16,
};

const T = Graph;

pub fn parse(input: []const u8) !T {
    var w: usize = 0;
    while (w < input.len and input[w] != '\n' and input[w] != '\r') : (w += 1) {}
    if (w == 0) return error.InvalidInput;

    var stride = w + 1;
    var grid_ptr: [*]const u8 = input.ptr;
    var actual_h: usize = 0;

    // Fast path only when uniform LF line endings match (input.len == h * (w+1) or h*(w+1)-1)
    if (w < input.len and input[w] == '\n' and input.len >= w * 3 and
        (input.len % stride == 0 or input.len % stride == w))
    {
        actual_h = (input.len + 1) / stride;
    } else {
        var h_cnt: usize = 0;
        var idx: usize = 0;
        while (idx < input.len) {
            if (input[idx] == '\n' or input[idx] == '\r') {
                idx += 1;
                continue;
            }
            h_cnt += 1;
            idx += w;
        }
        const buf = try alloc.alloc(u8, w * h_cnt);
        var r: usize = 0;
        idx = 0;
        while (idx < input.len and r < h_cnt) {
            if (input[idx] == '\n' or input[idx] == '\r') {
                idx += 1;
                continue;
            }
            @memcpy(buf[r * w ..][0..w], input[idx .. idx + w]);
            r += 1;
            idx += w;
        }
        stride = w;
        actual_h = r;
        grid_ptr = buf.ptr;
    }

    const n_cells = stride * actual_h;
    var node_id_stack: [32768]u16 = undefined;
    const node_id: []u16 = if (n_cells <= node_id_stack.len) node_id_stack[0..n_cells] else try alloc.alloc(u16, n_cells);
    @memset(node_id, INVALID_NODE);

    const si: isize = @intCast(stride);
    const offs: [4]isize = .{ 1, si, -1, -si };

    var node_pos_list: [2048]u32 = undefined;
    var num_nodes: u16 = 0;
    var s_pos: usize = 0;
    var e_pos: usize = 0;

    const V = @Vector(32, u8);
    const wall_v: V = @splat('#');
    const s_v: V = @splat('S');
    const e_v: V = @splat('E');
    const two_v: V = @splat(2);

    for (1..actual_h - 1) |r| {
        const row_base = r * stride;
        const row = grid_ptr + row_base;
        const up = row - stride;
        const dn = row + stride;

        var c: usize = 1;
        while (c + 32 <= w - 1) : (c += 32) {
            const cur: V = (row + c)[0..32].*;
            const open = cur != wall_v;
            const d_r: @Vector(32, u8) = @intFromBool((row + c + 1)[0..32].* != wall_v);
            const d_l: @Vector(32, u8) = @intFromBool((row + c - 1)[0..32].* != wall_v);
            const d_u: @Vector(32, u8) = @intFromBool((up + c)[0..32].* != wall_v);
            const d_d: @Vector(32, u8) = @intFromBool((dn + c)[0..32].* != wall_v);
            const deg_gt2 = (d_r + d_l + d_u + d_d) > two_v;
            const is_se = (cur == s_v) | (cur == e_v);
            var m: u32 = @bitCast(open & (deg_gt2 | is_se));
            while (m != 0) {
                const bit = @ctz(m);
                m &= m - 1;
                const p = row_base + c + bit;
                if (grid_ptr[p] == 'S') s_pos = p else if (grid_ptr[p] == 'E') e_pos = p;
                node_id[p] = num_nodes;
                node_pos_list[num_nodes] = @intCast(p);
                num_nodes += 1;
            }
        }
        while (c < w - 1) : (c += 1) {
            const p = row_base + c;
            const ch = grid_ptr[p];
            if (ch == '#') continue;
            var deg: usize = 0;
            if (grid_ptr[p + 1] != '#') deg += 1;
            if (grid_ptr[p - 1] != '#') deg += 1;
            if (grid_ptr[@intCast(@as(isize, @intCast(p)) + si)] != '#') deg += 1;
            if (grid_ptr[@intCast(@as(isize, @intCast(p)) - si)] != '#') deg += 1;
            if (deg >= 3 or ch == 'S' or ch == 'E') {
                if (ch == 'S') s_pos = p else if (ch == 'E') e_pos = p;
                node_id[p] = num_nodes;
                node_pos_list[num_nodes] = @intCast(p);
                num_nodes += 1;
            }
        }
    }

    const edges = try alloc.alloc([4]PackedEdge, num_nodes);
    const invalid_edge = PackedEdge{ .to = INVALID_NODE, .in_dir = 0, .interior = 0, .cost = 0 };
    for (edges) |*e| e.* = .{ invalid_edge, invalid_edge, invalid_edge, invalid_edge };

    for (0..num_nodes) |u| {
        const start_p: isize = @intCast(node_pos_list[u]);
        for (0..4) |d0| {
            if (edges[u][d0].to != INVALID_NODE) continue;
            const np: usize = @intCast(start_p + offs[d0]);
            if (grid_ptr[np] == '#') {
                edges[u][d0].to = DEAD_END;
                continue;
            }

            var cur: usize = np;
            var dir: usize = d0;
            var cost: u32 = 1;
            var interior: u16 = 0;

            while (node_id[cur] == INVALID_NODE) {
                const ci: isize = @intCast(cur);
                const f_pos: usize = @intCast(ci + offs[dir]);
                if (grid_ptr[f_pos] != '#') {
                    cur = f_pos;
                    cost += 1;
                    interior += 1;
                    continue;
                }
                const cw = (dir + 1) & 3;
                const cw_pos: usize = @intCast(ci + offs[cw]);
                if (grid_ptr[cw_pos] != '#') {
                    cur = cw_pos;
                    dir = cw;
                    cost += 1001;
                    interior += 1;
                    continue;
                }
                const ccw = (dir + 3) & 3;
                const ccw_pos: usize = @intCast(ci + offs[ccw]);
                if (grid_ptr[ccw_pos] != '#') {
                    cur = ccw_pos;
                    dir = ccw;
                    cost += 1001;
                    interior += 1;
                    continue;
                }
                cur = n_cells;
                break;
            }

            if (cur < n_cells) {
                const v = node_id[cur];
                edges[u][d0] = .{
                    .to = v,
                    .in_dir = @intCast(dir),
                    .interior = interior,
                    .cost = @intCast(cost),
                };
                edges[v][dir ^ 2] = .{
                    .to = @intCast(u),
                    .in_dir = @intCast(d0 ^ 2),
                    .interior = interior,
                    .cost = @intCast(cost),
                };
            } else {
                edges[u][d0].to = DEAD_END;
            }
        }
    }

    return .{
        .edges = edges,
        .num_nodes = num_nodes,
        .s_node = node_id[s_pos],
        .e_node = node_id[e_pos],
    };
}

const HeapItem = packed struct(u64) {
    dist: u32,
    state: u32,
};

fn runDijkstra(g: T, dist: []u32) u32 {
    @memset(dist, INF);

    var heap: [2048]HeapItem = undefined;
    var heap_len: usize = 0;

    const Heap = struct {
        inline fn push(h: *[2048]HeapItem, len: *usize, d: u32, st: u32) void {
            var idx = len.*;
            len.* = idx + 1;
            const item = HeapItem{ .dist = d, .state = st };
            while (idx > 0) {
                const p = (idx - 1) >> 2;
                if (h[p].dist <= d) break;
                h[idx] = h[p];
                idx = p;
            }
            h[idx] = item;
        }

        inline fn pop(h: *[2048]HeapItem, len: *usize) HeapItem {
            const top = h[0];
            const n = len.* - 1;
            len.* = n;
            if (n > 0) {
                const last = h[n];
                var idx: usize = 0;
                while (true) {
                    const c0 = (idx << 2) + 1;
                    if (c0 >= n) break;
                    var best_c = c0;
                    var best_d = h[c0].dist;
                    inline for (1..4) |k| {
                        const ck = c0 + k;
                        if (ck < n and h[ck].dist < best_d) {
                            best_d = h[ck].dist;
                            best_c = ck;
                        }
                    }
                    if (last.dist <= best_d) break;
                    h[idx] = h[best_c];
                    idx = best_c;
                }
                h[idx] = last;
            }
            return top;
        }
    };

    const s_state: u32 = @as(u32, g.s_node) << 2;
    dist[s_state] = 0;
    const edges = g.edges.ptr;

    const s_edges = edges[g.s_node];
    inline for (0..4) |d| {
        const e = s_edges[d];
        if (e.to < DEAD_END) {
            const turn_cost: u32 = switch (d) {
                0 => 0,
                1, 3 => 1000,
                2 => 2000,
                else => unreachable,
            };
            const nd = turn_cost + e.cost;
            const ns: u32 = (@as(u32, e.to) << 2) | e.in_dir;
            if (nd < dist[ns]) {
                dist[ns] = nd;
                Heap.push(&heap, &heap_len, nd, ns);
            }
        }
    }

    var best: u32 = INF;
    while (heap_len > 0) {
        const cur = Heap.pop(&heap, &heap_len);
        const d = cur.dist;
        if (d >= best) break;
        const st = cur.state;
        if (d > dist[st]) continue;

        const u: usize = st >> 2;
        if (u == g.e_node) {
            best = d;
            break;
        }

        const dir: usize = st & 3;
        const u_edges = edges[u];

        const e0 = u_edges[dir];
        if (e0.to < DEAD_END) {
            const nd = d + e0.cost;
            const ns: u32 = (@as(u32, e0.to) << 2) | e0.in_dir;
            if (nd < dist[ns]) {
                dist[ns] = nd;
                Heap.push(&heap, &heap_len, nd, ns);
            }
        }
        const cw = (dir + 1) & 3;
        const e1 = u_edges[cw];
        if (e1.to < DEAD_END) {
            const nd = d + 1000 + e1.cost;
            const ns: u32 = (@as(u32, e1.to) << 2) | e1.in_dir;
            if (nd < dist[ns]) {
                dist[ns] = nd;
                Heap.push(&heap, &heap_len, nd, ns);
            }
        }
        const ccw = (dir + 3) & 3;
        const e2 = u_edges[ccw];
        if (e2.to < DEAD_END) {
            const nd = d + 1000 + e2.cost;
            const ns: u32 = (@as(u32, e2.to) << 2) | e2.in_dir;
            if (nd < dist[ns]) {
                dist[ns] = nd;
                Heap.push(&heap, &heap_len, nd, ns);
            }
        }
    }

    return best;
}

pub fn solve1(g: T) !u32 {
    var stack_dist: [8192]u32 = undefined;
    const n_states: usize = @as(usize, g.num_nodes) * 4;
    const dist = if (n_states <= stack_dist.len) stack_dist[0..n_states] else try alloc.alloc(u32, n_states);
    return runDijkstra(g, dist);
}

pub fn solve2(g: T) !u32 {
    var stack_dist: [8192]u32 = undefined;
    const n_states: usize = @as(usize, g.num_nodes) * 4;
    const dist = if (n_states <= stack_dist.len) stack_dist[0..n_states] else try alloc.alloc(u32, n_states);
    const best = runDijkstra(g, dist);
    const edges = g.edges.ptr;

    var stack_on: [2048]u8 = undefined;
    var stack_vis: [8192]u8 = undefined;
    const on_node = if (g.num_nodes <= stack_on.len) stack_on[0..g.num_nodes] else try alloc.alloc(u8, g.num_nodes);
    const vis = if (n_states <= stack_vis.len) stack_vis[0..n_states] else try alloc.alloc(u8, n_states);
    @memset(on_node, 0);
    @memset(vis, 0);

    var queue: [4096]u32 = undefined;
    var q_tail: usize = 0;
    for (0..4) |d| {
        const s: u32 = (@as(u32, g.e_node) << 2) | @as(u32, @intCast(d));
        if (dist[s] == best) {
            vis[s] = 1;
            queue[q_tail] = s;
            q_tail += 1;
        }
    }

    var total_interior: u32 = 0;
    var q_head: usize = 0;
    while (q_head < q_tail) : (q_head += 1) {
        const st = queue[q_head];
        const v: usize = st >> 2;
        on_node[v] = 1;
        const dv = dist[st];
        if (v == g.s_node and dv == 0) continue;

        const in_dir: usize = st & 3;
        const rev = edges[v][in_dir ^ 2];
        const u: usize = rev.to;
        const out_dir: usize = rev.in_dir ^ 2;
        const e_cost: u32 = rev.cost;
        total_interior += rev.interior;
        on_node[u] = 1;

        if (dv < e_cost) continue;
        const target_turn_base = dv - e_cost;

        {
            const ps: u32 = (@as(u32, @intCast(u)) << 2) | @as(u32, @intCast(out_dir));
            if (dist[ps] == target_turn_base and vis[ps] == 0) {
                vis[ps] = 1;
                queue[q_tail] = ps;
                q_tail += 1;
            }
        }
        if (target_turn_base >= 1000) {
            const d_cw = (out_dir + 1) & 3;
            const ps1: u32 = (@as(u32, @intCast(u)) << 2) | @as(u32, @intCast(d_cw));
            if (dist[ps1] == target_turn_base - 1000 and vis[ps1] == 0) {
                vis[ps1] = 1;
                queue[q_tail] = ps1;
                q_tail += 1;
            }
            const d_ccw = (out_dir + 3) & 3;
            const ps2: u32 = (@as(u32, @intCast(u)) << 2) | @as(u32, @intCast(d_ccw));
            if (dist[ps2] == target_turn_base - 1000 and vis[ps2] == 0) {
                vis[ps2] = 1;
                queue[q_tail] = ps2;
                q_tail += 1;
            }
        }
        if (u == g.s_node and out_dir == 2 and target_turn_base == 2000) {
            const ps0: u32 = @as(u32, g.s_node) << 2;
            if (dist[ps0] == 0 and vis[ps0] == 0) {
                vis[ps0] = 1;
                queue[q_tail] = ps0;
                q_tail += 1;
            }
        }
    }

    var count: u32 = total_interior;
    for (on_node) |x| count += x;
    return count;
}

test "example" {
    const input1 =
        \\###############
        \\#.......#....E#
        \\#.#.###.#.###.#
        \\#.....#.#...#.#
        \\#.###.#####.#.#
        \\#.#.#.......#.#
        \\#.#.#####.###.#
        \\#...........#.#
        \\###.#.#####.#.#
        \\#...#.....#.#.#
        \\#.#.#.###.#.#.#
        \\#.....#...#.#.#
        \\#.###.#.#.#.#.#
        \\#S..#.....#...#
        \\###############
    ;
    const p1 = try parse(input1);
    try std.testing.expectEqual(@as(u32, 7036), try solve1(p1));
    try std.testing.expectEqual(@as(u32, 45), try solve2(p1));

    const input2 =
        \\#################
        \\#...#...#...#..E#
        \\#.#.#.#.#.#.#.#.#
        \\#.#.#.#...#...#.#
        \\#.#.#.#.###.#.#.#
        \\#...#.#.#.....#.#
        \\#.#.#.#.#.#####.#
        \\#.#...#.#.#.....#
        \\#.#.#####.#.###.#
        \\#.#.#.......#...#
        \\#.#.###.#####.###
        \\#.#.#...#.....#.#
        \\#.#.#.#####.###.#
        \\#.#.#.........#.#
        \\#.#.#.#########.#
        \\#S#.............#
        \\#################
    ;
    const p2 = try parse(input2);
    try std.testing.expectEqual(@as(u32, 11048), try solve1(p2));
    try std.testing.expectEqual(@as(u32, 64), try solve2(p2));
}
