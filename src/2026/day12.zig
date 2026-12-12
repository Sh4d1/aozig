const std = @import("std");
const aozig = @import("aozig");

pub var alloc: std.mem.Allocator = std.heap.page_allocator;

const INF: u64 = std.math.maxInt(u64) / 4;

// Unordered port pair index for (i, j) with 0 <= i < j < 4:
// (0,1)->0, (0,2)->1, (0,3)->2, (1,2)->3, (1,3)->4, (2,3)->5
const PAIR_IDX = [4][4]u8{
    .{ 255, 0, 1, 2 },
    .{ 0, 255, 3, 4 },
    .{ 1, 3, 255, 5 },
    .{ 2, 4, 5, 255 },
};

const T = struct {
    n: usize,
    num_rooms: usize,
    t_idx: usize,
    recs: []u8, // num_rooms * n * n
    muns: []u8, // num_rooms * n * n
};

pub fn parse(input: []const u8) !T {
    var name_to_idx: [128]i16 = @splat(-1);
    var raw_recs: [128][]const u8 = undefined;
    var raw_muns: [128][]const u8 = undefined;
    var num_rooms: usize = 0;
    var n: usize = 0;

    var i: usize = 0;
    const len = input.len;
    while (i < len) {
        while (i < len and input[i] != '"') : (i += 1) {}
        if (i >= len) break;
        i += 1;
        const name = input[i];
        while (i < len and input[i] != '\n') : (i += 1) {}
        while (i < len and (input[i] == '\n' or input[i] == '\r')) : (i += 1) {}

        const rec_start = i;
        var rows: usize = 0;
        while (i < len and input[i] != '\n' and input[i] != '\r') {
            while (i < len and input[i] != '\n' and input[i] != '\r') : (i += 1) {}
            rows += 1;
            if (i < len and input[i] == '\r') i += 1;
            if (i < len and input[i] == '\n') i += 1;
        }
        const rec_end = i;
        if (n == 0) n = rows;

        while (i < len and (input[i] == '\n' or input[i] == '\r')) : (i += 1) {}

        const mun_start = i;
        while (i < len and input[i] != '\n' and input[i] != '\r') {
            while (i < len and input[i] != '\n' and input[i] != '\r') : (i += 1) {}
            if (i < len and input[i] == '\r') i += 1;
            if (i < len and input[i] == '\n') i += 1;
        }
        const mun_end = i;

        name_to_idx[name] = @intCast(num_rooms);
        raw_recs[num_rooms] = input[rec_start..rec_end];
        raw_muns[num_rooms] = input[mun_start..mun_end];
        num_rooms += 1;
    }

    const area = n * n;
    const recs = try alloc.alloc(u8, num_rooms * area);
    const muns = try alloc.alloc(u8, num_rooms * area);

    for (0..num_rooms) |r| {
        const base = r * area;
        var idx: usize = 0;
        for (raw_recs[r]) |ch| {
            if (ch == '\n' or ch == '\r') continue;
            recs[base + idx] = @intCast(name_to_idx[ch]);
            idx += 1;
        }
        idx = 0;
        for (raw_muns[r]) |ch| {
            if (ch == '\n' or ch == '\r') continue;
            muns[base + idx] = ch;
            idx += 1;
        }
    }

    return .{
        .n = n,
        .num_rooms = num_rooms,
        .t_idx = @intCast(name_to_idx['T']),
        .recs = recs,
        .muns = muns,
    };
}

const Mat4 = [4][4]u64;

const GridPos = struct {
    idx: u16,
    r: u8,
    c: u8,
};

fn computeMundaneMat(mun: []const u8, n: usize, dist_buf: []u16, q_buf: []GridPos) Mat4 {
    var mat: Mat4 = @splat(@splat(INF));
    const mid = n / 2;
    const ports = [4]GridPos{
        .{ .idx = @intCast(0 * n + mid), .r = 0, .c = @intCast(mid) }, // N
        .{ .idx = @intCast((n - 1) * n + mid), .r = @intCast(n - 1), .c = @intCast(mid) }, // S
        .{ .idx = @intCast(mid * n + 0), .r = @intCast(mid), .c = 0 }, // W
        .{ .idx = @intCast(mid * n + (n - 1)), .r = @intCast(mid), .c = @intCast(n - 1) }, // E
    };
    const inner = [4]usize{
        1 * n + mid,
        (n - 2) * n + mid,
        mid * n + 1,
        mid * n + (n - 2),
    };

    inline for (0..4) |i| {
        mat[i][i] = 0;
    }

    const area = n * n;
    const n_u8: u8 = @intCast(n);
    var reached_mask: [4]u4 = @splat(0);

    for (0..3) |i| {
        if (mun[inner[i]] != '.') continue;
        if (reached_mask[i] != 0) {
            var any_higher = false;
            for (i + 1..4) |j| {
                if ((reached_mask[i] & (@as(u4, 1) << @intCast(j))) != 0) {
                    any_higher = true;
                    break;
                }
            }
            if (!any_higher) continue;
        }

        @memset(dist_buf[0..area], 0xFFFF);
        const start = ports[i];
        dist_buf[start.idx] = 0;
        var head: usize = 0;
        var tail: usize = 0;
        q_buf[tail] = start;
        tail += 1;

        while (head < tail) {
            const cur = q_buf[head];
            head += 1;
            const u: usize = cur.idx;
            const d = dist_buf[u] + 1;

            if (cur.r > 0) {
                const v = u - n;
                if (mun[v] == '.' and dist_buf[v] == 0xFFFF) {
                    dist_buf[v] = d;
                    q_buf[tail] = .{ .idx = @intCast(v), .r = cur.r - 1, .c = cur.c };
                    tail += 1;
                }
            }
            if (cur.r + 1 < n_u8) {
                const v = u + n;
                if (mun[v] == '.' and dist_buf[v] == 0xFFFF) {
                    dist_buf[v] = d;
                    q_buf[tail] = .{ .idx = @intCast(v), .r = cur.r + 1, .c = cur.c };
                    tail += 1;
                }
            }
            if (cur.c > 0) {
                const v = u - 1;
                if (mun[v] == '.' and dist_buf[v] == 0xFFFF) {
                    dist_buf[v] = d;
                    q_buf[tail] = .{ .idx = @intCast(v), .r = cur.r, .c = cur.c - 1 };
                    tail += 1;
                }
            }
            if (cur.c + 1 < n_u8) {
                const v = u + 1;
                if (mun[v] == '.' and dist_buf[v] == 0xFFFF) {
                    dist_buf[v] = d;
                    q_buf[tail] = .{ .idx = @intCast(v), .r = cur.r, .c = cur.c + 1 };
                    tail += 1;
                }
            }
        }

        var comp_mask: u4 = @as(u4, 1) << @intCast(i);
        for (i + 1..4) |j| {
            const dv = dist_buf[ports[j].idx];
            if (dv != 0xFFFF) {
                mat[i][j] = dv;
                mat[j][i] = dv;
                comp_mask |= @as(u4, 1) << @intCast(j);
            }
        }
        for (i + 1..4) |j| {
            if ((comp_mask & (@as(u4, 1) << @intCast(j))) != 0) {
                reached_mask[j] = comp_mask;
            }
        }
    }

    return mat;
}

const Rule = struct {
    out_var: u16,
    const_steps: u64,
    terms_start: u32,
    terms_len: u16,
};

const RecQueueItem = struct {
    state: u16,
    r: u8,
    c: u8,
};

const HeapNode = struct {
    dist: u64,
    node: u32,
};

const MinHeap = struct {
    items: []HeapNode,
    len: usize = 0,

    inline fn push(self: *MinHeap, item: HeapNode) void {
        var idx = self.len;
        self.len += 1;
        while (idx > 0) {
            const parent = (idx - 1) >> 1;
            if (self.items[parent].dist <= item.dist) break;
            self.items[idx] = self.items[parent];
            idx = parent;
        }
        self.items[idx] = item;
    }

    inline fn pop(self: *MinHeap) HeapNode {
        const top = self.items[0];
        self.len -= 1;
        if (self.len > 0) {
            const last = self.items[self.len];
            var idx: usize = 0;
            const half = self.len >> 1;
            while (idx < half) {
                var child = (idx << 1) + 1;
                const right = child + 1;
                if (right < self.len and self.items[right].dist < self.items[child].dist) {
                    child = right;
                }
                if (last.dist <= self.items[child].dist) break;
                self.items[idx] = self.items[child];
                idx = child;
            }
            self.items[idx] = last;
        }
        return top;
    }
};

fn dijkstraRoom(
    rec: []const u8,
    n: usize,
    cur: []const Mat4,
    start_port: usize,
    target_mask: u4,
    dist: []u64,
    heap: *MinHeap,
    out_dists: *[4]u64,
) void {
    const mid = n / 2;
    const targets = [4]u32{
        @intCast((0 * n + mid) * 4 + 0),
        @intCast(((n - 1) * n + mid) * 4 + 1),
        @intCast((mid * n + 0) * 4 + 2),
        @intCast((mid * n + (n - 1)) * 4 + 3),
    };
    const start_node = targets[start_port];
    const start_cell = start_node >> 2;
    const start_mat = &cur[rec[start_cell]];
    var has_edge = false;
    for (0..4) |np| {
        if (np != start_port and start_mat[start_port][np] < INF) {
            has_edge = true;
            break;
        }
    }
    if (!has_edge) return;

    const total_nodes = n * n * 4;
    @memset(dist[0..total_nodes], INF);
    dist[start_node] = 0;
    heap.len = 0;
    heap.push(.{ .dist = 0, .node = start_node });

    var remaining = target_mask;

    while (heap.len > 0) {
        const cur_item = heap.pop();
        const d = cur_item.dist;
        const u = cur_item.node;
        if (d > dist[u]) continue;

        inline for (0..4) |j| {
            if (u == targets[j]) {
                out_dists[j] = d;
                remaining &= ~(@as(u4, 1) << j);
                if (remaining == 0) return;
            }
        }

        const cell: usize = u >> 2;
        const p: usize = u & 3;
        const cm = &cur[rec[cell]];

        inline for (0..4) |np| {
            if (np != p) {
                const w = cm[p][np];
                if (w < INF) {
                    const nd = d + w;
                    const v: u32 = @intCast((cell << 2) | np);
                    if (nd < dist[v]) {
                        dist[v] = nd;
                        heap.push(.{ .dist = nd, .node = v });
                    }
                }
            }
        }

        const r = cell / n;
        const c = cell % n;
        switch (p) {
            0 => if (r > 0) {
                const v: u32 = @intCast(((cell - n) << 2) | 1);
                if (d + 1 < dist[v]) {
                    dist[v] = d + 1;
                    heap.push(.{ .dist = d + 1, .node = v });
                }
            },
            1 => if (r + 1 < n) {
                const v: u32 = @intCast(((cell + n) << 2) | 0);
                if (d + 1 < dist[v]) {
                    dist[v] = d + 1;
                    heap.push(.{ .dist = d + 1, .node = v });
                }
            },
            2 => if (c > 0) {
                const v: u32 = @intCast(((cell - 1) << 2) | 3);
                if (d + 1 < dist[v]) {
                    dist[v] = d + 1;
                    heap.push(.{ .dist = d + 1, .node = v });
                }
            },
            3 => if (c + 1 < n) {
                const v: u32 = @intCast(((cell + 1) << 2) | 2);
                if (d + 1 < dist[v]) {
                    dist[v] = d + 1;
                    heap.push(.{ .dist = d + 1, .node = v });
                }
            },
            else => unreachable,
        }
    }
}

fn solveExpansionsDijkstra(input: T, base_mats: []const Mat4, expansions: usize) !u64 {
    const num_rooms = input.num_rooms;
    const n = input.n;
    const area = n * n;

    var cur = try alloc.alloc(Mat4, num_rooms);
    defer alloc.free(cur);
    var nxt = try alloc.alloc(Mat4, num_rooms);
    defer alloc.free(nxt);
    @memcpy(cur, base_mats);

    const total_nodes = area * 4;
    const dist = try alloc.alloc(u64, total_nodes);
    defer alloc.free(dist);
    const heap_items = try alloc.alloc(HeapNode, total_nodes * 4);
    defer alloc.free(heap_items);
    var heap: MinHeap = .{ .items = heap_items };

    for (0..expansions) |_| {
        for (0..num_rooms) |r| {
            const rec = input.recs[r * area .. (r + 1) * area];
            var mat: Mat4 = @splat(@splat(INF));
            for (0..4) |i| mat[i][i] = 0;

            for (0..3) |i| {
                var out_d: [4]u64 = @splat(INF);
                var mask: u4 = 0;
                for (i + 1..4) |j| {
                    mask |= @as(u4, 1) << @intCast(j);
                }
                dijkstraRoom(rec, n, cur, i, mask, dist, &heap, &out_d);
                for (i + 1..4) |j| {
                    if (out_d[j] < INF) {
                        mat[i][j] = out_d[j];
                        mat[j][i] = out_d[j];
                    }
                }
            }
            nxt[r] = mat;
        }
        const tmp = cur;
        cur = nxt;
        nxt = tmp;
    }

    var out_d: [4]u64 = @splat(INF);
    const t_rec = input.recs[input.t_idx * area .. (input.t_idx + 1) * area];
    dijkstraRoom(t_rec, n, cur, 2, @as(u4, 1) << 3, dist, &heap, &out_d);
    return out_d[3];
}

fn solveExpansions(input: T, expansions: usize) !u64 {
    const num_rooms = input.num_rooms;
    const n = input.n;
    const area = n * n;

    var bfs_dist_stack: [1024]u16 = undefined;
    var bfs_q_stack: [1024]GridPos = undefined;
    var bfs_dist_heap: []u16 = &.{};
    var bfs_q_heap: []GridPos = &.{};
    defer if (bfs_dist_heap.len > 0) alloc.free(bfs_dist_heap);
    defer if (bfs_q_heap.len > 0) alloc.free(bfs_q_heap);

    const bfs_dist = if (area <= 1024) bfs_dist_stack[0..area] else blk: {
        bfs_dist_heap = try alloc.alloc(u16, area);
        break :blk bfs_dist_heap;
    };
    const bfs_q = if (area <= 1024) bfs_q_stack[0..area] else blk: {
        bfs_q_heap = try alloc.alloc(GridPos, area);
        break :blk bfs_q_heap;
    };

    var base_mats_stack: [64]Mat4 = undefined;
    var base_mats_heap: []Mat4 = &.{};
    defer if (base_mats_heap.len > 0) alloc.free(base_mats_heap);
    const base_mats = if (num_rooms <= 64) base_mats_stack[0..num_rooms] else blk: {
        base_mats_heap = try alloc.alloc(Mat4, num_rooms);
        break :blk base_mats_heap;
    };

    var comp_masks_stack: [64][4]u4 = undefined;
    var comp_masks_heap: [][4]u4 = &.{};
    defer if (comp_masks_heap.len > 0) alloc.free(comp_masks_heap);
    const comp_masks = if (num_rooms <= 64) comp_masks_stack[0..num_rooms] else blk: {
        comp_masks_heap = try alloc.alloc([4]u4, num_rooms);
        break :blk comp_masks_heap;
    };

    for (0..num_rooms) |r| {
        const mun = input.muns[r * area .. (r + 1) * area];
        const mat = computeMundaneMat(mun, n, bfs_dist, bfs_q);
        base_mats[r] = mat;
        for (0..4) |p| {
            var m: u4 = 0;
            for (0..4) |q| {
                if (mat[p][q] < INF) m |= @as(u4, 1) << @intCast(q);
            }
            comp_masks[r][p] = m;
        }
    }

    // Attempt acyclic linear-rule extraction: run ONE BFS per connected component of target ports
    // per room, verify acyclicity, and reconstruct all pairwise paths via LCA.
    const total_states = area * 4;
    var vis_stack: [4096]u16 = undefined;
    var parent_stack: [4096]u16 = undefined;
    var depth_stack: [4096]u16 = undefined;
    var par_exit_stack: [4096]u8 = undefined;
    var q_stack: [4096]RecQueueItem = undefined;

    var vis_heap: []u16 = &.{};
    var parent_heap: []u16 = &.{};
    var depth_heap: []u16 = &.{};
    var par_exit_heap: []u8 = &.{};
    var q_heap: []RecQueueItem = &.{};
    defer if (vis_heap.len > 0) alloc.free(vis_heap);
    defer if (parent_heap.len > 0) alloc.free(parent_heap);
    defer if (depth_heap.len > 0) alloc.free(depth_heap);
    defer if (par_exit_heap.len > 0) alloc.free(par_exit_heap);
    defer if (q_heap.len > 0) alloc.free(q_heap);

    const vis = if (total_states <= 4096) vis_stack[0..total_states] else blk: {
        vis_heap = try alloc.alloc(u16, total_states);
        break :blk vis_heap;
    };
    const parent = if (total_states <= 4096) parent_stack[0..total_states] else blk: {
        parent_heap = try alloc.alloc(u16, total_states);
        break :blk parent_heap;
    };
    const depth = if (total_states <= 4096) depth_stack[0..total_states] else blk: {
        depth_heap = try alloc.alloc(u16, total_states);
        break :blk depth_heap;
    };
    const par_exit = if (total_states <= 4096) par_exit_stack[0..total_states] else blk: {
        par_exit_heap = try alloc.alloc(u8, total_states);
        break :blk par_exit_heap;
    };
    const queue = if (total_states <= 4096) q_stack[0..total_states] else blk: {
        q_heap = try alloc.alloc(RecQueueItem, total_states);
        break :blk q_heap;
    };

    @memset(vis, 0);
    var stamp: u16 = 0;

    var rules_stack: [384]Rule = undefined;
    var rules_list: std.ArrayList(Rule) = .empty;
    defer rules_list.deinit(alloc);
    var rules_count: usize = 0;
    const use_stack_rules = num_rooms * 6 <= 384;

    var terms_stack: [8192]u16 = undefined;
    var terms_list: std.ArrayList(u16) = .empty;
    defer terms_list.deinit(alloc);
    var terms_count: usize = 0;
    var use_stack_terms = true;

    const num_vars = num_rooms * 6;
    var produced_stack: [384]bool = @splat(false);
    var produced_heap: []bool = &.{};
    defer if (produced_heap.len > 0) alloc.free(produced_heap);
    const produced = if (num_vars <= 384) produced_stack[0..num_vars] else blk: {
        produced_heap = try alloc.alloc(bool, num_vars);
        @memset(produced_heap, false);
        break :blk produced_heap;
    };

    const mid = n / 2;
    const n_u8: u8 = @intCast(n);
    const target_pos = [4]GridPos{
        .{ .idx = @intCast(0 * n + mid), .r = 0, .c = @intCast(mid) },
        .{ .idx = @intCast((n - 1) * n + mid), .r = @intCast(n - 1), .c = @intCast(mid) },
        .{ .idx = @intCast(mid * n + 0), .r = @intCast(mid), .c = 0 },
        .{ .idx = @intCast(mid * n + (n - 1)), .r = @intCast(mid), .c = @intCast(n - 1) },
    };
    const target_states = [4]u16{
        @intCast((@as(usize, target_pos[0].idx) << 2) | 0),
        @intCast((@as(usize, target_pos[1].idx) << 2) | 1),
        @intCast((@as(usize, target_pos[2].idx) << 2) | 2),
        @intCast((@as(usize, target_pos[3].idx) << 2) | 3),
    };

    var fallback_dijkstra = false;

    outer: for (0..num_rooms) |r| {
        const rec = input.recs[r * area .. (r + 1) * area];
        stamp += 1;
        if (stamp == 0) {
            @memset(vis, 0);
            stamp = 1;
        }

        for (0..3) |i| {
            const start_state = target_states[i];
            if (vis[start_state] == stamp) continue;

            const start_cell: usize = target_pos[i].idx;
            const start_mask = comp_masks[rec[start_cell]][i];
            if ((start_mask & ~(@as(u4, 1) << @intCast(i))) == 0) continue;

            var qh: usize = 0;
            var qt: usize = 0;

            inline for (0..4) |q| {
                if ((start_mask & (@as(u4, 1) << q)) != 0) {
                    vis[(start_cell << 2) | q] = stamp;
                }
            }
            parent[start_state] = 0xFFFF;
            depth[start_state] = 0;
            queue[qt] = .{ .state = start_state, .r = target_pos[i].r, .c = target_pos[i].c };
            qt += 1;

            var target_entry: [4]u16 = @splat(0xFFFF);
            target_entry[i] = start_state;

            while (qh < qt) {
                const item = queue[qh];
                qh += 1;
                const u = item.state;
                const cell: usize = u >> 2;
                const p_in: usize = u & 3;
                const mask = comp_masks[rec[cell]][p_in];
                const d_next = depth[u] + 1;

                inline for (0..4) |p_out| {
                    if (p_out != p_in and (mask & (@as(u4, 1) << p_out)) != 0) {
                        if (cell == target_pos[p_out].idx) {
                            target_entry[p_out] = u;
                        }

                        const has_nbr = switch (p_out) {
                            0 => item.r > 0,
                            1 => item.r + 1 < n_u8,
                            2 => item.c > 0,
                            3 => item.c + 1 < n_u8,
                            else => unreachable,
                        };
                        if (has_nbr) {
                            const ncell = switch (p_out) {
                                0 => cell - n,
                                1 => cell + n,
                                2 => cell - 1,
                                3 => cell + 1,
                                else => unreachable,
                            };
                            const np_in: usize = p_out ^ 1;
                            const nmask = comp_masks[rec[ncell]][np_in];
                            if ((nmask & ~(@as(u4, 1) << @intCast(np_in))) != 0) {
                                const v: u16 = @intCast((ncell << 2) | np_in);
                                if (vis[v] == stamp) {
                                    fallback_dijkstra = true;
                                    break :outer;
                                }
                                inline for (0..4) |q| {
                                    if ((nmask & (@as(u4, 1) << q)) != 0) {
                                        vis[(ncell << 2) | q] = stamp;
                                    }
                                }
                                parent[v] = u;
                                depth[v] = d_next;
                                par_exit[v] = @intCast(p_out);
                                queue[qt] = .{
                                    .state = v,
                                    .r = switch (p_out) {
                                        0 => item.r - 1,
                                        1 => item.r + 1,
                                        else => item.r,
                                    },
                                    .c = switch (p_out) {
                                        2 => item.c - 1,
                                        3 => item.c + 1,
                                        else => item.c,
                                    },
                                };
                                qt += 1;
                            }
                        }
                    }
                }
            }

            // Reconstruct unique path for EVERY pair (a, b) with a < b in this component via LCA
            for (i..3) |a| {
                if (target_entry[a] == 0xFFFF) continue;
                for (a + 1..4) |b| {
                    if (target_entry[b] == 0xFFFF) continue;

                    const t_start: u32 = @intCast(if (use_stack_terms) terms_count else terms_list.items.len);
                    var steps: u64 = 0;

                    var ua = target_entry[a];
                    var out_a: usize = a;
                    var ub = target_entry[b];
                    var out_b: usize = b;

                    while (ua != ub) {
                        if (depth[ua] >= depth[ub]) {
                            const c_cell: usize = ua >> 2;
                            const c_in: usize = ua & 3;
                            const var_id: u16 = @as(u16, rec[c_cell]) * 6 + PAIR_IDX[c_in][out_a];
                            if (use_stack_terms) {
                                if (terms_count < terms_stack.len) {
                                    terms_stack[terms_count] = var_id;
                                    terms_count += 1;
                                } else {
                                    use_stack_terms = false;
                                    try terms_list.appendSlice(alloc, terms_stack[0..terms_count]);
                                    try terms_list.append(alloc, var_id);
                                }
                            } else {
                                try terms_list.append(alloc, var_id);
                            }
                            steps += 1;
                            out_a = par_exit[ua];
                            ua = parent[ua];
                        } else {
                            const c_cell: usize = ub >> 2;
                            const c_in: usize = ub & 3;
                            const var_id: u16 = @as(u16, rec[c_cell]) * 6 + PAIR_IDX[c_in][out_b];
                            if (use_stack_terms) {
                                if (terms_count < terms_stack.len) {
                                    terms_stack[terms_count] = var_id;
                                    terms_count += 1;
                                } else {
                                    use_stack_terms = false;
                                    try terms_list.appendSlice(alloc, terms_stack[0..terms_count]);
                                    try terms_list.append(alloc, var_id);
                                }
                            } else {
                                try terms_list.append(alloc, var_id);
                            }
                            steps += 1;
                            out_b = par_exit[ub];
                            ub = parent[ub];
                        }
                    }

                    // LCA cell connects out_a and out_b
                    const lca_cell: usize = ua >> 2;
                    const lca_var: u16 = @as(u16, rec[lca_cell]) * 6 + PAIR_IDX[out_a][out_b];
                    if (use_stack_terms) {
                        if (terms_count < terms_stack.len) {
                            terms_stack[terms_count] = lca_var;
                            terms_count += 1;
                        } else {
                            use_stack_terms = false;
                            try terms_list.appendSlice(alloc, terms_stack[0..terms_count]);
                            try terms_list.append(alloc, lca_var);
                        }
                    } else {
                        try terms_list.append(alloc, lca_var);
                    }

                    const t_end: u32 = @intCast(if (use_stack_terms) terms_count else terms_list.items.len);
                    const out_var: u16 = @intCast(r * 6 + PAIR_IDX[a][b]);
                    produced[out_var] = true;
                    const rule: Rule = .{
                        .out_var = out_var,
                        .const_steps = steps,
                        .terms_start = t_start,
                        .terms_len = @intCast(t_end - t_start),
                    };
                    if (use_stack_rules) {
                        rules_stack[rules_count] = rule;
                        rules_count += 1;
                    } else {
                        try rules_list.append(alloc, rule);
                    }
                }
            }
        }
    }

    const rules = if (use_stack_rules) rules_stack[0..rules_count] else rules_list.items;
    const terms = if (use_stack_terms) terms_stack[0..terms_count] else terms_list.items;

    // Verify all referenced terms remain live across recursive expansions (needed when expansions > 0).
    if (!fallback_dijkstra and expansions > 0) {
        for (terms) |v| {
            if (!produced[v]) {
                fallback_dijkstra = true;
                break;
            }
        }
    }

    if (fallback_dijkstra) {
        return solveExpansionsDijkstra(input, base_mats, expansions);
    }

    var vals_a_stack: [384]u64 = undefined;
    var vals_b_stack: [384]u64 = undefined;
    var vals_a_heap: []u64 = &.{};
    var vals_b_heap: []u64 = &.{};
    defer if (vals_a_heap.len > 0) alloc.free(vals_a_heap);
    defer if (vals_b_heap.len > 0) alloc.free(vals_b_heap);

    var cur_vals = if (num_vars <= 384) vals_a_stack[0..num_vars] else blk: {
        vals_a_heap = try alloc.alloc(u64, num_vars);
        break :blk vals_a_heap;
    };
    var nxt_vals = if (num_vars <= 384) vals_b_stack[0..num_vars] else blk: {
        vals_b_heap = try alloc.alloc(u64, num_vars);
        break :blk vals_b_heap;
    };

    for (0..num_rooms) |r| {
        const m = &base_mats[r];
        cur_vals[r * 6 + 0] = m[0][1];
        cur_vals[r * 6 + 1] = m[0][2];
        cur_vals[r * 6 + 2] = m[0][3];
        cur_vals[r * 6 + 3] = m[1][2];
        cur_vals[r * 6 + 4] = m[1][3];
        cur_vals[r * 6 + 5] = m[2][3];
    }

    const target_var = input.t_idx * 6 + PAIR_IDX[2][3];

    for (0..expansions) |_| {
        for (rules) |rule| {
            var s = rule.const_steps;
            for (terms[rule.terms_start .. rule.terms_start + rule.terms_len]) |v| {
                s += cur_vals[v];
            }
            nxt_vals[rule.out_var] = s;
        }
        const tmp = cur_vals;
        cur_vals = nxt_vals;
        nxt_vals = tmp;
    }

    for (rules) |rule| {
        if (rule.out_var == target_var) {
            var s = rule.const_steps;
            for (terms[rule.terms_start .. rule.terms_start + rule.terms_len]) |v| {
                s += cur_vals[v];
            }
            return s;
        }
    }
    return 0;
}

pub fn solve1(input: T) !u64 {
    return solveExpansions(input, 8);
}

pub fn solve2(input: T) !u64 {
    _ = input;
    return 0;
}

test "example" {
    const input =
        \\Room "T":
        \\
        \\92tt9
        \\2929t
        \\TTt2T
        \\ttt29
        \\99t9t
        \\
        \\##.##
        \\##..#
        \\..#..
        \\#...#
        \\##.##
        \\
        \\
        \\Room "t":
        \\
        \\t9tt9
        \\9t2tt
        \\t9t9t
        \\tt22t
        \\9tt29
        \\
        \\##.##
        \\##..#
        \\..#..
        \\#..##
        \\##.##
        \\
        \\
        \\Room "9":
        \\
        \\92229
        \\ttt9t
        \\t2ttt
        \\t9t29
        \\9tt9t
        \\
        \\##.##
        \\###.#
        \\..#..
        \\#.###
        \\##.##
        \\
        \\
        \\Room "2":
        \\
        \\92299
        \\222t2
        \\222t2
        \\9t222
        \\29229
        \\
        \\##.##
        \\#..##
        \\..#..
        \\##..#
        \\##.##
    ;
    const parsed = try parse(input);
    try std.testing.expectEqual(@as(u64, 40), try solveExpansions(parsed, 0));
    try std.testing.expectEqual(@as(u64, 19472200), try solve1(parsed));
    try std.testing.expectEqual(@as(u64, 0), try solve2(parsed));
}
