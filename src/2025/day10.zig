const std = @import("std");
const aozig = @import("aozig");

pub var alloc: std.mem.Allocator = std.heap.page_allocator;

const max_lights = 16;
const max_btns = 15; // +1 for RHS fits in 16-lane SIMD vector

const Machine = struct {
    target: u16,
    n_lights: u8,
    n_btns: u8,
    btns: [max_btns]u16,
    jolts: [max_lights]u16,
};

const T = []Machine;

pub fn parse(input: []const u8) !T {
    var list: std.ArrayList(Machine) = .empty;
    var i: usize = 0;
    while (i < input.len) {
        while (i < input.len and input[i] <= ' ') : (i += 1) {}
        if (i >= input.len) break;

        if (input[i] != '[') return error.InvalidInput;
        i += 1;
        var target: u16 = 0;
        var n_lights: u8 = 0;
        while (i < input.len and input[i] != ']') : (i += 1) {
            if (input[i] == '#') target |= @as(u16, 1) << @intCast(n_lights);
            n_lights += 1;
        }
        i += 1;

        var btns: [max_btns]u16 = @splat(0);
        var n_btns: u8 = 0;
        while (i < input.len) {
            while (i < input.len and input[i] == ' ') : (i += 1) {}
            if (i >= input.len or input[i] != '(') break;
            i += 1;
            var mask: u16 = 0;
            while (i < input.len and input[i] != ')') {
                var num: u4 = 0;
                while (i < input.len and input[i] >= '0' and input[i] <= '9') : (i += 1) {
                    num = num * 10 + @as(u4, @intCast(input[i] - '0'));
                }
                mask |= @as(u16, 1) << num;
                if (i < input.len and input[i] == ',') i += 1;
            }
            i += 1;
            btns[n_btns] = mask;
            n_btns += 1;
        }

        if (i >= input.len or input[i] != '{') return error.InvalidInput;
        i += 1;
        var jolts: [max_lights]u16 = @splat(0);
        var j_idx: usize = 0;
        while (i < input.len and input[i] != '}') {
            var num: u16 = 0;
            while (i < input.len and input[i] >= '0' and input[i] <= '9') : (i += 1) {
                num = num * 10 + (input[i] - '0');
            }
            jolts[j_idx] = num;
            j_idx += 1;
            if (i < input.len and input[i] == ',') i += 1;
        }
        if (i < input.len and input[i] == '}') i += 1;

        try list.append(alloc, .{
            .target = target,
            .n_lights = n_lights,
            .n_btns = n_btns,
            .btns = btns,
            .jolts = jolts,
        });
    }
    return list.toOwnedSlice(alloc);
}

const Col16 = @Vector(16, u16);

fn solveMachine1(m: Machine) usize {
    const rows = m.n_lights;
    const cols = m.n_btns;
    // Pack each row into u16: bits 0..cols-1 are buttons, bit cols is target.
    var mat_arr: [16]u16 = @splat(0);
    for (0..cols) |c| {
        var mask = m.btns[c];
        const cbit = @as(u16, 1) << @intCast(c);
        while (mask != 0) : (mask &= mask - 1) {
            mat_arr[@ctz(mask)] |= cbit;
        }
    }
    {
        var t = m.target;
        const rhs_bit = @as(u16, 1) << @intCast(cols);
        while (t != 0) : (t &= t - 1) {
            mat_arr[@ctz(t)] |= rhs_bit;
        }
    }

    var mat: Col16 = mat_arr;
    const zero_v: Col16 = @splat(0);
    var piv_col: [max_lights]u8 = undefined;
    var is_piv: u16 = 0;
    var rank: usize = 0;

    for (0..cols) |c| {
        const cbit = @as(u16, 1) << @intCast(c);
        const cbit_v: Col16 = @splat(cbit);
        const hit_mask: u16 = @bitCast((mat & cbit_v) != zero_v);
        const avail = hit_mask & (@as(u16, 0xffff) << @intCast(rank)) & ((@as(u16, 1) << @intCast(rows)) - 1);
        if (avail == 0) continue;
        const p: usize = @ctz(avail);
        var arr: [16]u16 = mat;
        if (p != rank) {
            std.mem.swap(u16, &arr[rank], &arr[p]);
            mat = arr;
        }
        const prow = arr[rank];
        const hit = (mat & cbit_v) != zero_v;
        mat ^= @select(u16, hit, @as(Col16, @splat(prow)), zero_v);
        arr = mat;
        arr[rank] = prow;
        mat = arr;
        piv_col[rank] = @intCast(c);
        is_piv |= cbit;
        rank += 1;
    }

    mat_arr = mat;
    const rhs_bit = @as(u16, 1) << @intCast(cols);
    var base: u16 = 0;
    for (0..rank) |r| {
        if ((mat_arr[r] & rhs_bit) != 0) base |= @as(u16, 1) << @intCast(piv_col[r]);
    }

    var basis: [max_btns]u16 = undefined;
    var n_free: usize = 0;
    var free_bits = ((@as(u16, 1) << @intCast(cols)) - 1) & ~is_piv;
    while (free_bits != 0) : (free_bits &= free_bits - 1) {
        const c: u4 = @intCast(@ctz(free_bits));
        const cbit = @as(u16, 1) << c;
        var v: u16 = cbit;
        for (0..rank) |r| {
            if ((mat_arr[r] & cbit) != 0) v |= @as(u16, 1) << @intCast(piv_col[r]);
        }
        basis[n_free] = v;
        n_free += 1;
    }

    var cur = base;
    var best: usize = @popCount(cur);
    const total = @as(usize, 1) << @intCast(n_free);
    for (1..total) |step| {
        cur ^= basis[@ctz(step)];
        const w: usize = @popCount(cur);
        if (w < best) best = w;
    }
    return best;
}

pub fn solve1(input: T) !usize {
    var total: usize = 0;
    for (input) |m| total += solveMachine1(m);
    return total;
}

const Row16 = @Vector(16, i32);

fn gcdU64(a_in: u64, b_in: u64) u64 {
    var a = a_in;
    var b = b_in;
    while (b != 0) {
        const t = a % b;
        a = b;
        b = t;
    }
    return a;
}

fn reduceRow(row: *Row16, len: usize) void {
    const arr: [16]i32 = row.*;
    var g: u64 = 0;
    for (arr[0..len]) |v| {
        if (v != 0) {
            g = gcdU64(g, @abs(v));
            if (g == 1) return;
        }
    }
    if (g > 1) {
        const gi: i32 = @intCast(g);
        row.* = @divExact(row.*, @as(Row16, @splat(gi)));
    }
}

const Level = struct {
    n_pos: u8,
    n_neg: u8,
    n_zero: u8,
    pos_r: [max_lights]u8,
    neg_r: [max_lights]u8,
    zero_r: [max_lights]u8,
    coef_col: Row16,
    max_add: [max_lights]i32,
};

const System = struct {
    rank: usize,
    n_free: usize,
    denom: [max_lights]i32,
    levels: [max_btns]Level,
    free_ub: [max_btns]i32,
    obj_l: i64,
    obj_slope: [max_btns]i64,
    min_obj_rem: [max_btns]i64,
    n_nonunit: u8,
    nonunit_r: [max_lights]u8,
    best: i64,

    fn search(self: *System, idx: usize, cur_obj: i64, rem: Row16) void {
        const lv = &self.levels[idx];
        const rem_arr: [16]i32 = rem;
        const coef_arr: [16]i32 = lv.coef_col;
        const slope = self.obj_slope[idx];

        if (idx + 1 == self.n_free) {
            var lo: i32 = 0;
            var hi: i32 = self.free_ub[idx];

            if (self.best < std.math.maxInt(i64)) {
                const rhs_o = (self.best - 1) * self.obj_l - cur_obj;
                if (slope > 0) {
                    if (rhs_o < 0) return;
                    const cap = @divTrunc(rhs_o, slope);
                    if (cap < hi) hi = @intCast(cap);
                } else if (slope < 0) {
                    if (rhs_o < 0) {
                        const need = @divTrunc(-rhs_o + (-slope) - 1, -slope);
                        if (need > lo) {
                            if (need > hi) return;
                            lo = @intCast(need);
                        }
                    }
                } else if (rhs_o < 0) {
                    return;
                }
                if (lo > hi) return;
            }

            for (lv.zero_r[0..lv.n_zero]) |r| {
                const rv = rem_arr[r];
                if (rv < 0) return;
                const d = self.denom[r];
                if (d != 1 and @rem(rv, d) != 0) return;
            }
            for (lv.pos_r[0..lv.n_pos]) |r| {
                const rv = rem_arr[r];
                if (rv < 0) return;
                const c = coef_arr[r];
                hi = @min(hi, if (c == 1) rv else @divTrunc(rv, c));
                if (lo > hi) return;
            }
            for (lv.neg_r[0..lv.n_neg]) |r| {
                const rv = rem_arr[r];
                if (rv < 0) {
                    const c = -coef_arr[r];
                    lo = @max(lo, if (c == 1) -rv else @divTrunc(-rv + c - 1, c));
                    if (lo > hi) return;
                }
            }

            if (self.n_nonunit == 0) {
                const x: i64 = if (slope < 0) hi else lo;
                const val = @divExact(cur_obj + slope * x, self.obj_l);
                if (val < self.best) self.best = val;
                return;
            }

            if (slope < 0) {
                var x = hi;
                while (x >= lo) : (x -= 1) {
                    if (self.checkLeaf(x, cur_obj, &rem_arr, &coef_arr)) return;
                }
            } else {
                var x = lo;
                while (x <= hi) : (x += 1) {
                    if (self.checkLeaf(x, cur_obj, &rem_arr, &coef_arr)) return;
                }
            }
            return;
        }

        var lo: i32 = 0;
        var hi: i32 = self.free_ub[idx];
        for (lv.zero_r[0..lv.n_zero]) |r| {
            if (rem_arr[r] + lv.max_add[r] < 0) return;
        }
        for (lv.pos_r[0..lv.n_pos]) |r| {
            const b = rem_arr[r] + lv.max_add[r];
            if (b < 0) return;
            const c = coef_arr[r];
            hi = @min(hi, if (c == 1) b else @divTrunc(b, c));
            if (lo > hi) return;
        }
        for (lv.neg_r[0..lv.n_neg]) |r| {
            const b = rem_arr[r] + lv.max_add[r];
            if (b < 0) {
                const c = -coef_arr[r];
                lo = @max(lo, if (c == 1) -b else @divTrunc(-b + c - 1, c));
                if (lo > hi) return;
            }
        }

        if (slope < 0) {
            var x = hi;
            while (x >= lo) : (x -= 1) {
                const next_obj = cur_obj + slope * @as(i64, x);
                if (self.best < std.math.maxInt(i64) and next_obj + self.min_obj_rem[idx] > (self.best - 1) * self.obj_l) break;
                const next_rem = rem - lv.coef_col * @as(Row16, @splat(x));
                self.search(idx + 1, next_obj, next_rem);
            }
        } else {
            var x = lo;
            while (x <= hi) : (x += 1) {
                const next_obj = cur_obj + slope * @as(i64, x);
                if (self.best < std.math.maxInt(i64) and next_obj + self.min_obj_rem[idx] > (self.best - 1) * self.obj_l) break;
                const next_rem = rem - lv.coef_col * @as(Row16, @splat(x));
                self.search(idx + 1, next_obj, next_rem);
            }
        }
    }

    inline fn checkLeaf(self: *System, x: i32, cur_obj: i64, rem_arr: *const [16]i32, coef_arr: *const [16]i32) bool {
        for (self.nonunit_r[0..self.n_nonunit]) |r| {
            const num = rem_arr[r] - coef_arr[r] * x;
            if (@rem(num, self.denom[r]) != 0) return false;
        }
        const val = @divExact(cur_obj + self.obj_slope[self.n_free - 1] * @as(i64, x), self.obj_l);
        if (val < self.best) self.best = val;
        return true;
    }
};

fn solveMachine2(m: Machine) usize {
    const rows = m.n_lights;
    const cols = m.n_btns;

    var ub: [max_btns]i32 = undefined;
    var order: [max_btns]u8 = undefined;
    for (0..cols) |c| {
        order[c] = @intCast(c);
        var limit: i32 = std.math.maxInt(i32);
        var mask = m.btns[c];
        while (mask != 0) : (mask &= mask - 1) {
            limit = @min(limit, @as(i32, m.jolts[@ctz(mask)]));
        }
        ub[c] = if (limit == std.math.maxInt(i32)) 0 else limit;
    }
    // Pivot on largest-ub buttons first so free variables get the smallest upper bounds.
    for (0..cols) |i| {
        var best_j = i;
        for (i + 1..cols) |j| {
            if (ub[order[j]] > ub[order[best_j]]) best_j = j;
        }
        std.mem.swap(u8, &order[i], &order[best_j]);
    }

    var mat: [max_lights][16]i32 align(64) = undefined;
    for (0..rows) |r| {
        mat[r] = @splat(0);
        const bit = @as(u16, 1) << @intCast(r);
        for (0..cols) |c| {
            if ((m.btns[order[c]] & bit) != 0) mat[r][c] = 1;
        }
        mat[r][cols] = m.jolts[r];
    }

    var piv_col: [max_lights]u8 = undefined;
    var is_piv: u16 = 0;
    var rank: usize = 0;
    for (0..cols) |c| {
        var p: ?usize = null;
        for (rank..rows) |r| {
            const v = mat[r][c];
            if (v != 0) {
                if (v == 1 or v == -1) {
                    p = r;
                    break;
                }
                if (p == null or @abs(v) < @abs(mat[p.?][c])) p = r;
            }
        }
        const pr = p orelse continue;
        if (pr != rank) std.mem.swap([16]i32, &mat[rank], &mat[pr]);
        var prow: Row16 = mat[rank];
        if (mat[rank][c] < 0) {
            prow = -prow;
            mat[rank] = prow;
        }
        if (mat[rank][c] > 1) {
            reduceRow(&prow, cols + 1);
            mat[rank] = prow;
        }
        const piv = mat[rank][c];

        for (0..rows) |r| {
            if (r == rank) continue;
            const b = mat[r][c];
            if (b == 0) continue;
            var rv: Row16 = mat[r];
            if (piv == 1) {
                if (b == 1) {
                    rv -= prow;
                } else if (b == -1) {
                    rv += prow;
                } else {
                    rv -= prow * @as(Row16, @splat(b));
                }
            } else {
                const g: i32 = @intCast(gcdU64(@abs(piv), @abs(b)));
                const a = @divExact(piv, g);
                const bs = @divExact(b, g);
                rv = rv * @as(Row16, @splat(a)) - prow * @as(Row16, @splat(bs));
                reduceRow(&rv, cols + 1);
            }
            mat[r] = rv;
        }
        piv_col[rank] = @intCast(c);
        is_piv |= @as(u16, 1) << @intCast(c);
        rank += 1;
    }

    var free_cols: [max_btns]u8 = undefined;
    var n_free: usize = 0;
    for (0..cols) |c| {
        if ((is_piv & (@as(u16, 1) << @intCast(c))) == 0) {
            free_cols[n_free] = @intCast(c);
            n_free += 1;
        }
    }

    if (n_free == 0) {
        var sum: i32 = 0;
        for (0..rank) |r| {
            const d = mat[r][piv_col[r]];
            sum += if (d == 1) mat[r][cols] else @divExact(mat[r][cols], d);
        }
        return @intCast(sum);
    }

    // Order free variables by increasing upper bound.
    for (0..n_free) |i| {
        var best_j = i;
        for (i + 1..n_free) |j| {
            if (ub[order[free_cols[j]]] < ub[order[free_cols[best_j]]]) best_j = j;
        }
        std.mem.swap(u8, &free_cols[i], &free_cols[best_j]);
    }

    var sys: System = .{
        .rank = rank,
        .n_free = n_free,
        .denom = undefined,
        .levels = undefined,
        .free_ub = undefined,
        .obj_l = 1,
        .obj_slope = undefined,
        .min_obj_rem = undefined,
        .n_nonunit = 0,
        .nonunit_r = undefined,
        .best = std.math.maxInt(i64),
    };

    for (0..n_free) |f| sys.free_ub[f] = ub[order[free_cols[f]]];

    var rem_arr: [16]i32 = @splat(0);
    var obj_l: u64 = 1;
    for (0..rank) |r| {
        if (mat[r][piv_col[r]] > 1) {
            var rv: Row16 = mat[r];
            reduceRow(&rv, cols + 1);
            mat[r] = rv;
        }
        const d = mat[r][piv_col[r]];
        sys.denom[r] = d;
        rem_arr[r] = mat[r][cols];
        if (d != 1) {
            sys.nonunit_r[sys.n_nonunit] = @intCast(r);
            sys.n_nonunit += 1;
            const du: u64 = @intCast(d);
            obj_l = (obj_l / gcdU64(obj_l, du)) * du;
        }
    }
    sys.obj_l = @intCast(obj_l);

    var obj_base: i64 = 0;
    for (0..rank) |r| {
        obj_base += @as(i64, rem_arr[r]) * @divExact(sys.obj_l, @as(i64, sys.denom[r]));
    }

    for (0..n_free) |f| {
        var lv = &sys.levels[f];
        lv.n_pos = 0;
        lv.n_neg = 0;
        lv.n_zero = 0;
        var col_arr: [16]i32 = @splat(0);
        var slope: i64 = sys.obj_l;
        const fc = free_cols[f];
        for (0..rank) |r| {
            const c = mat[r][fc];
            col_arr[r] = c;
            if (c > 0) {
                lv.pos_r[lv.n_pos] = @intCast(r);
                lv.n_pos += 1;
            } else if (c < 0) {
                lv.neg_r[lv.n_neg] = @intCast(r);
                lv.n_neg += 1;
            } else {
                lv.zero_r[lv.n_zero] = @intCast(r);
                lv.n_zero += 1;
            }
            if (c != 0) {
                slope -= @as(i64, c) * @divExact(sys.obj_l, @as(i64, sys.denom[r]));
            }
        }
        lv.coef_col = col_arr;
        sys.obj_slope[f] = slope;
    }

    for (0..rank) |r| {
        var acc: i32 = 0;
        var f = n_free;
        while (f > 0) {
            f -= 1;
            sys.levels[f].max_add[r] = acc;
            const c = mat[r][free_cols[f]];
            if (c < 0) acc += (-c) * sys.free_ub[f];
        }
    }
    {
        var acc: i64 = 0;
        var f = n_free;
        while (f > 0) {
            f -= 1;
            sys.min_obj_rem[f] = acc;
            if (sys.obj_slope[f] < 0) acc += sys.obj_slope[f] * @as(i64, sys.free_ub[f]);
        }
    }

    sys.search(0, obj_base, rem_arr);
    return @intCast(sys.best);
}

pub fn solve2(input: T) !usize {
    var total: usize = 0;
    for (input) |m| total += solveMachine2(m);
    return total;
}

test "example" {
    const input =
        \\[.##.] (3) (1,3) (2) (2,3) (0,2) (0,1) {3,5,4,7}
        \\[...#.] (0,2,3,4) (2,3) (0,4) (0,1,2) (1,2,3,4) {7,5,12,7,2}
        \\[.###.#] (0,1,2,3,4) (0,3,4) (0,1,2,4,5) (1,2) {10,11,11,5,10,5}
    ;
    const parsed = try parse(input);
    try std.testing.expectEqual(@as(usize, 7), try solve1(parsed));
    try std.testing.expectEqual(@as(usize, 33), try solve2(parsed));
}
