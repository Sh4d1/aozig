const std = @import("std");
const aozig = @import("aozig");

pub var alloc: std.mem.Allocator = std.heap.page_allocator;

const max_lights = 16;
const max_btns = 16;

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
        while (i < input.len and (input[i] == '\n' or input[i] == '\r' or input[i] == ' ')) : (i += 1) {}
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

fn solveMachine1(m: Machine) usize {
    const rows = m.n_lights;
    const cols = m.n_btns;
    var mat: [max_lights]u32 = @splat(0);
    for (0..cols) |c| {
        var mask = m.btns[c];
        const cbit = @as(u32, 1) << @intCast(c);
        while (mask != 0) : (mask &= mask - 1) {
            mat[@ctz(mask)] |= cbit;
        }
    }
    {
        var t = m.target;
        const rhs_bit = @as(u32, 1) << @intCast(cols);
        while (t != 0) : (t &= t - 1) {
            mat[@ctz(t)] |= rhs_bit;
        }
    }

    var piv_col: [max_lights]u8 = undefined;
    var is_piv: u16 = 0;
    var rank: usize = 0;
    for (0..cols) |c| {
        const cbit = @as(u32, 1) << @intCast(c);
        var p = rank;
        while (p < rows and (mat[p] & cbit) == 0) : (p += 1) {}
        if (p == rows) continue;
        std.mem.swap(u32, &mat[rank], &mat[p]);
        const prow = mat[rank];
        for (0..rank) |r| {
            if ((mat[r] & cbit) != 0) mat[r] ^= prow;
        }
        for (rank + 1..rows) |r| {
            if ((mat[r] & cbit) != 0) mat[r] ^= prow;
        }
        piv_col[rank] = @intCast(c);
        is_piv |= @as(u16, 1) << @intCast(c);
        rank += 1;
    }

    const rhs_bit = @as(u32, 1) << @intCast(cols);
    var base: u16 = 0;
    for (0..rank) |r| {
        if ((mat[r] & rhs_bit) != 0) base |= @as(u16, 1) << @intCast(piv_col[r]);
    }

    var basis: [max_btns]u16 = undefined;
    var n_free: usize = 0;
    for (0..cols) |c| {
        if ((is_piv & (@as(u16, 1) << @intCast(c))) != 0) continue;
        var v: u16 = @as(u16, 1) << @intCast(c);
        const cbit = @as(u32, 1) << @intCast(c);
        for (0..rank) |r| {
            if ((mat[r] & cbit) != 0) v |= @as(u16, 1) << @intCast(piv_col[r]);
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

fn gcdU32(a_in: u32, b_in: u32) u32 {
    var a = a_in;
    var b = b_in;
    while (b != 0) {
        const t = a % b;
        a = b;
        b = t;
    }
    return a;
}

fn reduceRow(row: []i32) void {
    var g: u32 = 0;
    for (row) |v| {
        if (v != 0) {
            g = gcdU32(g, @abs(v));
            if (g == 1) return;
        }
    }
    if (g > 1) {
        const gi: i32 = @intCast(g);
        for (row) |*v| v.* = @divExact(v.*, gi);
    }
}

const System = struct {
    rank: usize,
    n_free: usize,
    denom: [max_lights]i32,
    coef: [max_lights][max_btns]i32,
    max_add: [max_lights][max_btns]i32,
    free_ub: [max_btns]i32,
    last_slope_neg: bool,
    all_unit_denom: bool,
    best: i32,

    fn search(self: *System, idx: usize, cur_free_sum: i32, rem: *[max_lights]i32) void {
        if (idx + 1 == self.n_free) {
            var lo: i32 = 0;
            var hi: i32 = self.free_ub[idx];
            for (0..self.rank) |r| {
                const c = self.coef[r][idx];
                const rv = rem[r];
                if (c > 0) {
                    if (rv < 0) return;
                    hi = @min(hi, if (c == 1) rv else @divTrunc(rv, c));
                } else if (c < 0) {
                    if (rv < 0) {
                        const need = if (c == -1) -rv else @divTrunc(-rv + (-c) - 1, -c);
                        lo = @max(lo, need);
                    }
                } else {
                    if (rv < 0) return;
                    const d = self.denom[r];
                    if (d != 1 and @rem(rv, d) != 0) return;
                }
                if (lo > hi) return;
            }

            if (self.all_unit_denom) {
                const x = if (self.last_slope_neg) hi else lo;
                var total = cur_free_sum + x;
                for (0..self.rank) |r| {
                    total += rem[r] - self.coef[r][idx] * x;
                }
                if (total < self.best) self.best = total;
                return;
            }

            if (self.last_slope_neg) {
                var x = hi;
                while (x >= lo) : (x -= 1) {
                    if (self.checkLeaf(x, cur_free_sum, rem)) return;
                }
            } else {
                var x = lo;
                while (x <= hi) : (x += 1) {
                    if (self.checkLeaf(x, cur_free_sum, rem)) return;
                }
            }
            return;
        }

        var lo: i32 = 0;
        var hi: i32 = self.free_ub[idx];
        for (0..self.rank) |r| {
            const c = self.coef[r][idx];
            const bound = rem[r] + self.max_add[r][idx];
            if (c > 0) {
                if (bound < 0) return;
                hi = @min(hi, if (c == 1) bound else @divTrunc(bound, c));
            } else if (c < 0) {
                if (bound < 0) {
                    const need = if (c == -1) -bound else @divTrunc(-bound + (-c) - 1, -c);
                    lo = @max(lo, need);
                }
            } else {
                if (bound < 0) return;
            }
            if (lo > hi) return;
        }

        var next_rem: [max_lights]i32 = undefined;
        var x = lo;
        while (x <= hi) : (x += 1) {
            if (cur_free_sum + x >= self.best) break;
            for (0..self.rank) |r| {
                next_rem[r] = rem[r] - self.coef[r][idx] * x;
            }
            self.search(idx + 1, cur_free_sum + x, &next_rem);
        }
    }

    fn checkLeaf(self: *System, x: i32, cur_free_sum: i32, rem: *const [max_lights]i32) bool {
        var total = cur_free_sum + x;
        const last = self.n_free - 1;
        for (0..self.rank) |r| {
            const num = rem[r] - self.coef[r][last] * x;
            const d = self.denom[r];
            if (d == 1) {
                total += num;
            } else {
                if (@rem(num, d) != 0) return false;
                total += @divExact(num, d);
            }
        }
        if (total < self.best) self.best = total;
        return true;
    }
};

fn solveMachine2(m: Machine) usize {
    const rows = m.n_lights;
    const cols = m.n_btns;
    var mat: [max_lights][max_btns + 1]i32 = undefined;
    for (0..rows) |r| {
        const bit = @as(u16, 1) << @intCast(r);
        for (0..cols) |c| {
            mat[r][c] = if ((m.btns[c] & bit) != 0) 1 else 0;
        }
        mat[r][cols] = m.jolts[r];
    }

    var ub: [max_btns]i32 = undefined;
    for (0..cols) |c| {
        var limit: i32 = std.math.maxInt(i32);
        var mask = m.btns[c];
        while (mask != 0) : (mask &= mask - 1) {
            limit = @min(limit, @as(i32, m.jolts[@ctz(mask)]));
        }
        ub[c] = if (limit == std.math.maxInt(i32)) 0 else limit;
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
        if (pr != rank) std.mem.swap([max_btns + 1]i32, &mat[rank], &mat[pr]);
        if (mat[rank][c] < 0) {
            for (0..cols + 1) |k| mat[rank][k] = -mat[rank][k];
        }
        if (mat[rank][c] > 1) reduceRow(mat[rank][0 .. cols + 1]);
        const piv = mat[rank][c];

        for (0..rows) |r| {
            if (r == rank or mat[r][c] == 0) continue;
            if (piv == 1) {
                const b = mat[r][c];
                if (b == 1) {
                    for (0..cols + 1) |k| mat[r][k] -= mat[rank][k];
                } else if (b == -1) {
                    for (0..cols + 1) |k| mat[r][k] += mat[rank][k];
                } else {
                    for (0..cols + 1) |k| mat[r][k] -= mat[rank][k] * b;
                }
            } else {
                const g: i32 = @intCast(gcdU32(@abs(piv), @abs(mat[r][c])));
                const a = @divExact(piv, g);
                const b = @divExact(mat[r][c], g);
                for (0..cols + 1) |k| {
                    mat[r][k] = mat[r][k] * a - mat[rank][k] * b;
                }
                reduceRow(mat[r][0 .. cols + 1]);
            }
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

    // Order free variables by increasing upper bound to minimize outer loops.
    for (0..n_free) |i| {
        var best_j = i;
        for (i + 1..n_free) |j| {
            if (ub[free_cols[j]] < ub[free_cols[best_j]]) best_j = j;
        }
        std.mem.swap(u8, &free_cols[i], &free_cols[best_j]);
    }

    var sys: System = .{
        .rank = rank,
        .n_free = n_free,
        .denom = undefined,
        .coef = undefined,
        .max_add = undefined,
        .free_ub = undefined,
        .last_slope_neg = false,
        .all_unit_denom = true,
        .best = std.math.maxInt(i32),
    };

    for (0..n_free) |f| sys.free_ub[f] = ub[free_cols[f]];

    var rem: [max_lights]i32 = undefined;
    for (0..rank) |r| {
        if (mat[r][piv_col[r]] > 1) reduceRow(mat[r][0 .. cols + 1]);
        const d = mat[r][piv_col[r]];
        sys.denom[r] = d;
        if (d != 1) sys.all_unit_denom = false;
        rem[r] = mat[r][cols];
        for (0..n_free) |f| {
            sys.coef[r][f] = mat[r][free_cols[f]];
        }
        var acc: i32 = 0;
        var f = n_free;
        while (f > 0) {
            f -= 1;
            sys.max_add[r][f] = acc;
            if (sys.coef[r][f] < 0) acc += (-sys.coef[r][f]) * sys.free_ub[f];
        }
    }

    // Exact sign of 1 - sum_r (coef[r][last] / denom[r]).
    var s_num: i64 = 1;
    var s_den: i64 = 1;
    const last = n_free - 1;
    for (0..rank) |r| {
        const c: i64 = sys.coef[r][last];
        if (c == 0) continue;
        const d: i64 = sys.denom[r];
        s_num = s_num * d - c * s_den;
        s_den = s_den * d;
        const g: i64 = @intCast(gcdU32(@intCast(@abs(s_num)), @intCast(@abs(s_den))));
        s_num = @divExact(s_num, g);
        s_den = @divExact(s_den, g);
    }
    sys.last_slope_neg = s_num < 0;

    sys.search(0, 0, &rem);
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
