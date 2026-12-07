const std = @import("std");
const aozig = @import("aozig");

pub var alloc: std.mem.Allocator = std.heap.page_allocator;

pub const AtInstr = struct {
    dst: u16,
    x: i32,
    y: i32,
};

pub const FromInstr = struct {
    dst: u16,
    src: u16,
    dx: i32,
    dy: i32,
};

pub const BetweenInstr = struct {
    dst: u16,
    a: u16,
    b: u16,
};

pub const Parsed = struct {
    ats: []AtInstr,
    froms: []FromInstr,
    betweens: []BetweenInstr,
    n_vars: u16,
    shovel_id: ?u16,
    x_id: ?u16,
};

const T = Parsed;

fn packName(s: []const u8) u64 {
    var k: u64 = 0;
    for (s) |c| {
        k = (k << 5) | @as(u64, c - 'A' + 1);
    }
    return k;
}

const SHOVEL_KEY: u64 = packName("SHOVEL");
const X_KEY: u64 = packName("X");

const NameMap = struct {
    keys: []u64,
    vals: []u16,
    mask: usize,
    count: u16,

    fn init(min_cap: usize) !NameMap {
        var cap: usize = 256;
        while (cap < min_cap) cap <<= 1;
        const keys = try alloc.alloc(u64, cap);
        @memset(keys, 0);
        const vals = try alloc.alloc(u16, cap);
        return .{ .keys = keys, .vals = vals, .mask = cap - 1, .count = 0 };
    }

    inline fn getOrAdd(self: *NameMap, key: u64) u16 {
        var idx: usize = @intCast((key *% 0x9e3779b97f4a7c15) >> 32);
        idx &= self.mask;
        while (true) {
            const k = self.keys[idx];
            if (k == key) return self.vals[idx];
            if (k == 0) {
                const id = self.count;
                self.count += 1;
                self.keys[idx] = key;
                self.vals[idx] = id;
                return id;
            }
            idx = (idx + 1) & self.mask;
        }
    }

    fn get(self: *const NameMap, key: u64) ?u16 {
        var idx: usize = @intCast((key *% 0x9e3779b97f4a7c15) >> 32);
        idx &= self.mask;
        while (true) {
            const k = self.keys[idx];
            if (k == key) return self.vals[idx];
            if (k == 0) return null;
            idx = (idx + 1) & self.mask;
        }
    }
};

inline fn readNameKey(data: []const u8, pos: *usize) u64 {
    var i = pos.*;
    var k: u64 = 0;
    while (i < data.len) : (i += 1) {
        const c = data[i];
        if (c < 'A' or c > 'Z') break;
        k = (k << 5) | @as(u64, c - 'A' + 1);
    }
    pos.* = i;
    return k;
}

inline fn readI32(data: []const u8, pos: *usize) i32 {
    var i = pos.*;
    var neg = false;
    if (i < data.len) {
        if (data[i] == '-') {
            neg = true;
            i += 1;
        } else if (data[i] == '+') {
            i += 1;
        }
    }
    var val: i32 = 0;
    while (i < data.len) : (i += 1) {
        const c = data[i];
        if (c < '0' or c > '9') break;
        val = val * 10 + @as(i32, c - '0');
    }
    pos.* = i;
    return if (neg) -val else val;
}

pub fn parse(input: []const u8) !T {
    const est_lines = @max(16, input.len / 12);
    var map = try NameMap.init(est_lines * 2);
    var ats = try std.ArrayList(AtInstr).initCapacity(alloc, est_lines / 4 + 4);
    var froms = try std.ArrayList(FromInstr).initCapacity(alloc, est_lines / 2 + 4);
    var betweens = try std.ArrayList(BetweenInstr).initCapacity(alloc, est_lines / 2 + 4);

    var i: usize = 0;
    const len = input.len;
    while (i < len) {
        while (i < len and (input[i] == '\n' or input[i] == '\r')) : (i += 1) {}
        if (i >= len) break;

        const dst_key = readNameKey(input, &i);
        const dst = map.getOrAdd(dst_key);
        // Skip " is "
        i += 4;

        const c = input[i];
        if (c == 'a') {
            // "at <x>,<y>"
            i += 3;
            const x = readI32(input, &i);
            i += 1; // ','
            const y = readI32(input, &i);
            try ats.append(alloc, .{ .dst = dst, .x = x, .y = y });
        } else if (c == 'b') {
            // "between <A> and <B>"
            i += 8;
            const a_key = readNameKey(input, &i);
            i += 5; // " and "
            const b_key = readNameKey(input, &i);
            const a = map.getOrAdd(a_key);
            const b = map.getOrAdd(b_key);
            try betweens.append(alloc, .{ .dst = dst, .a = a, .b = b });
        } else {
            // "<dx>,<dy> from <SRC>"
            const dx = readI32(input, &i);
            i += 1; // ','
            const dy = readI32(input, &i);
            i += 6; // " from "
            const src_key = readNameKey(input, &i);
            const src = map.getOrAdd(src_key);
            try froms.append(alloc, .{ .dst = dst, .src = src, .dx = dx, .dy = dy });
        }
    }

    return .{
        .ats = ats.items,
        .froms = froms.items,
        .betweens = betweens.items,
        .n_vars = map.count,
        .shovel_id = map.get(SHOVEL_KEY),
        .x_id = map.get(X_KEY),
    };
}

const EvalState = enum(u8) { unknown, visiting, resolved, unresolvable };

const RuleRef = struct {
    // tag: 0 = from, 1 = between
    kind: u8,
    idx: u16,
    next: u32,
};

const DfsCtx = struct {
    froms: []const FromInstr,
    betweens: []const BetweenInstr,
    head: []const u32,
    refs: []const RuleRef,
    state: []EvalState,
    xs: []i64,
    ys: []i64,

    fn eval(self: *DfsCtx, v: u16) bool {
        switch (self.state[v]) {
            .resolved => return true,
            .visiting, .unresolvable => return false,
            .unknown => {},
        }
        self.state[v] = .visiting;
        var cur = self.head[v];
        while (cur != std.math.maxInt(u32)) {
            const r = self.refs[cur];
            cur = r.next;
            if (r.kind == 0) {
                const f = self.froms[r.idx];
                if (self.eval(f.src)) {
                    self.xs[v] = self.xs[f.src] + f.dx;
                    self.ys[v] = self.ys[f.src] + f.dy;
                    self.state[v] = .resolved;
                    return true;
                }
            } else {
                const b = self.betweens[r.idx];
                if (self.eval(b.a) and self.eval(b.b)) {
                    self.xs[v] = @divExact(self.xs[b.a] + self.xs[b.b], 2);
                    self.ys[v] = @divExact(self.ys[b.a] + self.ys[b.b], 2);
                    self.state[v] = .resolved;
                    return true;
                }
            }
        }
        self.state[v] = .unresolvable;
        return false;
    }
};

pub fn solve1(input: T) ![]const u8 {
    const n: usize = input.n_vars;
    const target = input.shovel_id orelse return error.NoShovel;

    const state = try alloc.alloc(EvalState, n);
    @memset(state, .unknown);
    const xs = try alloc.alloc(i64, n);
    const ys = try alloc.alloc(i64, n);

    for (input.ats) |a| {
        state[a.dst] = .resolved;
        xs[a.dst] = a.x;
        ys[a.dst] = a.y;
    }

    const head = try alloc.alloc(u32, n);
    @memset(head, std.math.maxInt(u32));
    const refs = try alloc.alloc(RuleRef, input.froms.len + input.betweens.len);
    var ri: u32 = 0;
    for (input.froms, 0..) |f, idx| {
        refs[ri] = .{ .kind = 0, .idx = @intCast(idx), .next = head[f.dst] };
        head[f.dst] = ri;
        ri += 1;
    }
    for (input.betweens, 0..) |b, idx| {
        refs[ri] = .{ .kind = 1, .idx = @intCast(idx), .next = head[b.dst] };
        head[b.dst] = ri;
        ri += 1;
    }

    var ctx = DfsCtx{
        .froms = input.froms,
        .betweens = input.betweens,
        .head = head,
        .refs = refs,
        .state = state,
        .xs = xs,
        .ys = ys,
    };
    if (ctx.eval(target)) {
        return std.fmt.allocPrint(alloc, "{d},{d}", .{ xs[target], ys[target] });
    }
    const xy = try solveTarget(input, target);
    return std.fmt.allocPrint(alloc, "{d},{d}", .{ xy[0], xy[1] });
}

// Mersenne prime 2^31 - 1: modular multiplication without hardware division
const MOD: u32 = 2147483647;

inline fn modNorm(v: i64) u32 {
    const r = @rem(v, @as(i64, MOD));
    return @intCast(if (r < 0) r + @as(i64, MOD) else r);
}

inline fn modAdd(a: u32, b: u32) u32 {
    const s = a +% b;
    return if (s >= MOD) s - MOD else s;
}

inline fn modSub(a: u32, b: u32) u32 {
    return if (a >= b) a - b else a + (MOD - b);
}

inline fn modMul(a: u32, b: u32) u32 {
    const p: u64 = @as(u64, a) * @as(u64, b);
    var t: u64 = (p & MOD) + (p >> 31);
    if (t >= MOD) t -= MOD;
    return @intCast(t);
}

fn modInv(a: u32) u32 {
    var base = a;
    var exp: u32 = MOD - 2;
    var res: u32 = 1;
    while (exp > 0) : (exp >>= 1) {
        if ((exp & 1) != 0) res = modMul(res, base);
        base = modMul(base, base);
    }
    return res;
}

inline fn modToSigned(v: u32) i64 {
    return if (v > MOD / 2) @as(i64, v) - @as(i64, MOD) else @as(i64, v);
}

const Dsu = struct {
    parent: []u16,
    ox: []i64,
    oy: []i64,

    fn init(n: usize) !Dsu {
        const parent = try alloc.alloc(u16, n);
        const ox = try alloc.alloc(i64, n);
        const oy = try alloc.alloc(i64, n);
        for (0..n) |i| {
            parent[i] = @intCast(i);
            ox[i] = 0;
            oy[i] = 0;
        }
        return .{ .parent = parent, .ox = ox, .oy = oy };
    }

    fn find(self: *Dsu, u: u16) struct { root: u16, ox: i64, oy: i64 } {
        if (self.parent[u] == u) return .{ .root = u, .ox = 0, .oy = 0 };
        const res = self.find(self.parent[u]);
        self.parent[u] = res.root;
        self.ox[u] += res.ox;
        self.oy[u] += res.oy;
        return .{ .root = res.root, .ox = self.ox[u], .oy = self.oy[u] };
    }

    fn unite(self: *Dsu, y: u16, x: u16, dx: i64, dy: i64) void {
        const fy = self.find(y);
        const fx = self.find(x);
        if (fy.root == fx.root) return;
        self.parent[fy.root] = fx.root;
        self.ox[fy.root] = fx.ox + dx - fy.ox;
        self.oy[fy.root] = fx.oy + dy - fy.oy;
    }
};

fn SmallList(comptime Elem: type, comptime cap: usize) type {
    return struct {
        const Self = @This();
        inline_buf: [cap]Elem = undefined,
        heap: []Elem = &.{},
        len: u16 = 0,

        inline fn slice(self: *Self) []Elem {
            return if (self.heap.len != 0) self.heap[0..self.len] else self.inline_buf[0..self.len];
        }

        inline fn constSlice(self: *const Self) []const Elem {
            return if (self.heap.len != 0) self.heap[0..self.len] else self.inline_buf[0..self.len];
        }

        fn append(self: *Self, item: Elem) !void {
            if (self.heap.len == 0) {
                if (self.len < cap) {
                    self.inline_buf[self.len] = item;
                    self.len += 1;
                    return;
                }
                const new_buf = try alloc.alloc(Elem, cap * 2);
                @memcpy(new_buf[0..cap], &self.inline_buf);
                self.heap = new_buf;
            } else if (self.len == self.heap.len) {
                const new_buf = try alloc.alloc(Elem, self.heap.len * 2);
                @memcpy(new_buf[0..self.len], self.heap[0..self.len]);
                self.heap = new_buf;
            }
            self.heap[self.len] = item;
            self.len += 1;
        }

        inline fn swapRemove(self: *Self, idx: usize) void {
            const s = self.slice();
            self.len -= 1;
            s[idx] = s[self.len];
        }

        inline fn removeValue(self: *Self, val: Elem) void {
            const s = self.slice();
            for (s, 0..) |x, i| {
                if (x == val) {
                    self.len -= 1;
                    s[i] = s[self.len];
                    return;
                }
            }
        }
    };
}

const Term = struct {
    var_id: u16,
    coef: u32,
};

const SparseRow = struct {
    terms: SmallList(Term, 16) = .{},
    rx: u32 = 0,
    ry: u32 = 0,
    active: bool = true,
};

fn addInitTerm(row: *SparseRow, var_id: u16, delta: u32) !void {
    if (delta == 0) return;
    const s = row.terms.slice();
    for (s, 0..) |*t, idx| {
        if (t.var_id == var_id) {
            const nv = modAdd(t.coef, delta);
            if (nv == 0) {
                row.terms.swapRemove(idx);
            } else {
                t.coef = nv;
            }
            return;
        }
    }
    try row.terms.append(.{ .var_id = var_id, .coef = delta });
}

fn solveTarget(input: T, target_id: u16) !struct { i64, i64 } {
    const n: usize = input.n_vars;
    var dsu = try Dsu.init(n);

    for (input.froms) |f| {
        dsu.unite(f.dst, f.src, f.dx, f.dy);
    }

    const known = try alloc.alloc(bool, n);
    @memset(known, false);
    const kx = try alloc.alloc(i64, n);
    const ky = try alloc.alloc(i64, n);

    for (input.ats) |a| {
        const f = dsu.find(a.dst);
        known[f.root] = true;
        kx[f.root] = @as(i64, a.x) - f.ox;
        ky[f.root] = @as(i64, a.y) - f.oy;
    }

    const ft = dsu.find(target_id);
    const target_root = ft.root;
    if (known[target_root]) {
        return .{ kx[target_root] + ft.ox, ky[target_root] + ft.oy };
    }

    // Build initial sparse rows from `between` equations, compacting active variable IDs
    const var_remap = try alloc.alloc(u16, n);
    @memset(var_remap, std.math.maxInt(u16));
    var m_vars: u16 = 0;

    const rows = try alloc.alloc(SparseRow, input.betweens.len);
    var n_rows: usize = 0;

    for (input.betweens) |b| {
        const fz = dsu.find(b.dst);
        const fa = dsu.find(b.a);
        const fb = dsu.find(b.b);

        var row = SparseRow{};
        var rhs_x: i64 = fa.ox + fb.ox - 2 * fz.ox;
        var rhs_y: i64 = fa.oy + fb.oy - 2 * fz.oy;

        const entries = [_]struct { r: u16, c: i64 }{
            .{ .r = fz.root, .c = 2 },
            .{ .r = fa.root, .c = -1 },
            .{ .r = fb.root, .c = -1 },
        };
        for (entries) |e| {
            if (known[e.r]) {
                rhs_x -= e.c * kx[e.r];
                rhs_y -= e.c * ky[e.r];
            } else {
                var cid = var_remap[e.r];
                if (cid == std.math.maxInt(u16)) {
                    cid = m_vars;
                    m_vars += 1;
                    var_remap[e.r] = cid;
                }
                try addInitTerm(&row, cid, modNorm(e.c));
            }
        }
        if (row.terms.len == 0) continue;
        row.rx = modNorm(rhs_x);
        row.ry = modNorm(rhs_y);
        rows[n_rows] = row;
        n_rows += 1;
    }

    const target_cid = var_remap[target_root];
    if (target_cid == std.math.maxInt(u16)) return error.Unsolvable;

    const var_rows = try alloc.alloc(SmallList(u16, 8), m_vars);
    for (0..m_vars) |i| var_rows[i] = .{};

    var single_stack = try std.ArrayList(u16).initCapacity(alloc, 32);
    var deg1_stack = try std.ArrayList(u16).initCapacity(alloc, 64);

    for (rows[0..n_rows], 0..) |*row, ri| {
        if (row.terms.len == 1) {
            try single_stack.append(alloc, @intCast(ri));
        }
        for (row.terms.constSlice()) |t| {
            try var_rows[t.var_id].append(@intCast(ri));
        }
    }

    for (0..m_vars) |vi| {
        if (vi != target_cid and var_rows[vi].len == 1) {
            try deg1_stack.append(alloc, @intCast(vi));
        }
    }

    // Sparse Markowitz elimination mod MOD
    while (true) {
        var elim_var: u16 = 0;
        var piv_idx: u16 = 0;
        var have_pivot = false;

        // 1. Drain 1-term rows (either target is solved, or zero-fill-in elimination)
        while (single_stack.pop()) |sri| {
            const row = &rows[sri];
            if (!row.active) continue;
            if (row.terms.len == 0) {
                row.active = false;
                continue;
            }
            if (row.terms.len != 1) continue;
            const t = row.terms.constSlice()[0];
            if (t.var_id == target_cid) {
                const inv = modInv(t.coef);
                const vx = modToSigned(modMul(row.rx, inv));
                const vy = modToSigned(modMul(row.ry, inv));
                return .{ vx + ft.ox, vy + ft.oy };
            }
            elim_var = t.var_id;
            piv_idx = sri;
            have_pivot = true;
            break;
        }

        // 2. Drain degree-1 non-target variables (discard their sole row)
        if (!have_pivot) {
            var peeled = false;
            while (deg1_stack.pop()) |dv| {
                if (dv == target_cid or var_rows[dv].len != 1) continue;
                const ri = var_rows[dv].constSlice()[0];
                var row = &rows[ri];
                if (!row.active) continue;
                row.active = false;
                for (row.terms.constSlice()) |t| {
                    var_rows[t.var_id].removeValue(ri);
                    if (t.var_id != target_cid and var_rows[t.var_id].len == 1) {
                        try deg1_stack.append(alloc, t.var_id);
                    }
                }
                peeled = true;
            }
            if (peeled) continue;

            // 3. Pick non-target variable with smallest degree >= 2
            var best_v: u16 = std.math.maxInt(u16);
            var best_deg: u16 = std.math.maxInt(u16);
            for (0..m_vars) |vi| {
                if (vi == target_cid) continue;
                const d = var_rows[vi].len;
                if (d > 1 and d < best_deg) {
                    best_deg = d;
                    best_v = @intCast(vi);
                    if (d == 2) break;
                }
            }
            if (best_v == std.math.maxInt(u16)) return error.Unsolvable;
            elim_var = best_v;

            var best_len: u16 = std.math.maxInt(u16);
            for (var_rows[best_v].constSlice()) |ri| {
                const l = rows[ri].terms.len;
                if (l < best_len) {
                    best_len = l;
                    piv_idx = ri;
                }
            }
        }

        // Retire pivot row and eliminate elim_var from all remaining rows containing it
        rows[piv_idx].active = false;
        const piv_terms = rows[piv_idx].terms.constSlice();
        const piv_rx = rows[piv_idx].rx;
        const piv_ry = rows[piv_idx].ry;
        var piv_coef: u32 = 0;
        for (piv_terms) |t| {
            var_rows[t.var_id].removeValue(piv_idx);
            if (t.var_id == elim_var) {
                piv_coef = t.coef;
            } else if (t.var_id != target_cid and var_rows[t.var_id].len == 1) {
                try deg1_stack.append(alloc, t.var_id);
            }
        }
        const piv_inv = modInv(piv_coef);

        // Copy target row indices to a small stack buffer (or heap if > 32)
        const target_cnt = var_rows[elim_var].len;
        var stack_targets: [32]u16 = undefined;
        const targets: []const u16 = if (target_cnt <= stack_targets.len) blk: {
            @memcpy(stack_targets[0..target_cnt], var_rows[elim_var].constSlice());
            break :blk stack_targets[0..target_cnt];
        } else try alloc.dupe(u16, var_rows[elim_var].constSlice());

        for (targets) |ri| {
            var row = &rows[ri];
            if (!row.active) continue;
            var row_coef: u32 = 0;
            for (row.terms.constSlice()) |t| {
                if (t.var_id == elim_var) {
                    row_coef = t.coef;
                    break;
                }
            }
            if (row_coef == 0) continue;
            const factor = modMul(row_coef, piv_inv);

            for (piv_terms) |pt| {
                const sub_val = modMul(factor, pt.coef);
                var found = false;
                const rslice = row.terms.slice();
                for (rslice, 0..) |*rt, idx| {
                    if (rt.var_id == pt.var_id) {
                        found = true;
                        const nv = modSub(rt.coef, sub_val);
                        if (nv == 0) {
                            row.terms.swapRemove(idx);
                            var_rows[pt.var_id].removeValue(ri);
                            if (pt.var_id != target_cid and var_rows[pt.var_id].len == 1) {
                                try deg1_stack.append(alloc, pt.var_id);
                            }
                        } else {
                            rt.coef = nv;
                        }
                        break;
                    }
                }
                if (!found and sub_val != 0) {
                    try row.terms.append(.{ .var_id = pt.var_id, .coef = MOD - sub_val });
                    try var_rows[pt.var_id].append(ri);
                }
            }
            row.rx = modSub(row.rx, modMul(factor, piv_rx));
            row.ry = modSub(row.ry, modMul(factor, piv_ry));

            if (row.terms.len == 1) {
                try single_stack.append(alloc, ri);
            } else if (row.terms.len == 0) {
                row.active = false;
            }
        }
    }
}

pub fn solve2(input: T) ![]const u8 {
    const target = input.x_id orelse return error.NoX;
    const xy = try solveTarget(input, target);
    return std.fmt.allocPrint(alloc, "{d},{d}", .{ xy[0], xy[1] });
}

test "example" {
    const input =
        \\A is at 10606,13707
        \\B is +17,-161 from A
        \\C is -91,+60 from D
        \\E is at 10379,13888
        \\G is +0,-0 from H
        \\SHOVEL is between F and C
        \\F is at 9960,13817
        \\D is between E and B
    ;
    const parsed = try parse(input);
    try std.testing.expectEqualStrings("10185,13797", try solve1(parsed));
    const xy = try solveTarget(parsed, parsed.shovel_id.?);
    try std.testing.expectEqual(@as(i64, 10185), xy[0]);
    try std.testing.expectEqual(@as(i64, 13797), xy[1]);
}

test "coupled system" {
    // System requiring simultaneous elimination:
    // A = (0, 0), B = (12, 6)
    // X is between A and Y  => 2X - Y = (0, 0)
    // Y is between X and B  => 2Y - X = (12, 6)
    // => 3X = (12, 6) => X = (4, 2), Y = (8, 4)
    const input =
        \\A is at 0,0
        \\B is at 12,6
        \\X is between A and Y
        \\Y is between X and B
        \\G is +1,-1 from H
    ;
    const parsed = try parse(input);
    try std.testing.expectEqualStrings("4,2", try solve2(parsed));
}
