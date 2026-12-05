const std = @import("std");
const aozig = @import("aozig");

pub var alloc: std.mem.Allocator = std.heap.page_allocator;

const Button = union(enum) {
    append: struct { val: u64, pow10: u64 },
    mul: u64,
    div: u64,
    replace_digit: struct { from: u8, to: u8 },
    replace_str: struct { from: []const u8, to: []const u8 },
    oct,
    bksp,

    fn apply(self: Button, val: u64) u64 {
        return switch (self) {
            .append => |a| val * a.pow10 + a.val,
            .mul => |m| val * m,
            .div => |d| val / d,
            .replace_digit => |r| {
                if (val == 0) return if (r.from == 0) r.to else 0;
                var res: u64 = 0;
                var place: u64 = 1;
                var n = val;
                while (n > 0) {
                    const d: u8 = @intCast(n % 10);
                    n /= 10;
                    const nd: u64 = if (d == r.from) r.to else d;
                    res += nd * place;
                    place *= 10;
                }
                return res;
            },
            .replace_str => |r| {
                var in_buf: [32]u8 = undefined;
                const s = std.fmt.bufPrint(&in_buf, "{d}", .{val}) catch unreachable;
                var res: u64 = 0;
                var i: usize = 0;
                while (i < s.len) {
                    if (i + r.from.len <= s.len and std.mem.eql(u8, s[i .. i + r.from.len], r.from)) {
                        for (r.to) |ch| res = res * 10 + (ch - '0');
                        i += r.from.len;
                    } else {
                        res = res * 10 + (s[i] - '0');
                        i += 1;
                    }
                }
                return res;
            },
            .oct => {
                var res: u64 = 0;
                var place: u64 = 1;
                var n = val;
                while (n > 0) {
                    res += (n & 7) * place;
                    n >>= 3;
                    place *= 10;
                }
                return res;
            },
            .bksp => val / 10,
        };
    }
};

const T = struct {
    buttons: [32]Button,
    len: usize,

    fn slice(self: *const T) []const Button {
        return self.buttons[0..self.len];
    }
};

pub fn parse(input: []const u8) !T {
    var out = T{ .buttons = undefined, .len = 0 };
    var i: usize = 0;
    while (i < input.len) {
        if (input[i] != '[') {
            i += 1;
            continue;
        }
        const start = i + 1;
        var end = start;
        while (end < input.len and input[end] != ']') : (end += 1) {}
        const tok = input[start..end];
        i = end + 1;

        const btn: Button = if (std.mem.eql(u8, tok, "oct"))
            .oct
        else if (std.mem.eql(u8, tok, "bksp"))
            .bksp
        else if (tok[0] == '*')
            .{ .mul = try std.fmt.parseInt(u64, tok[1..], 10) }
        else if (tok[0] == '/')
            .{ .div = try std.fmt.parseInt(u64, tok[1..], 10) }
        else if (std.mem.indexOf(u8, tok, "->")) |arrow| blk: {
            const from = tok[0..arrow];
            const to = tok[arrow + 2 ..];
            if (from.len == 1 and to.len == 1) {
                break :blk .{ .replace_digit = .{ .from = from[0] - '0', .to = to[0] - '0' } };
            }
            break :blk .{ .replace_str = .{ .from = from, .to = to } };
        } else blk: {
            const val = try std.fmt.parseInt(u64, tok, 10);
            var pow10: u64 = 1;
            for (0..tok.len) |_| pow10 *= 10;
            break :blk .{ .append = .{ .val = val, .pow10 = pow10 } };
        };

        out.buttons[out.len] = btn;
        out.len += 1;
    }
    return out;
}

pub fn solve1(input: T) !usize {
    const buttons = input.slice();
    var seen_bits: [256]u64 = @splat(0);
    seen_bits[0] = 1;

    var large_seen: ?std.AutoHashMap(u64, void) = null;
    defer if (large_seen) |*m| m.deinit();

    var f0: [32]u64 = undefined;
    var f1: [1024]u64 = undefined;
    var f0_len: usize = 0;
    var f1_len: usize = 0;

    var sum: u64 = 0;

    const addVal = struct {
        inline fn call(
            nv: u64,
            bits: *[256]u64,
            lseen: *?std.AutoHashMap(u64, void),
            total: *u64,
        ) !bool {
            if (nv < 16384) {
                const idx = nv >> 6;
                const mask = @as(u64, 1) << @truncate(nv);
                if ((bits[idx] & mask) != 0) return false;
                bits[idx] |= mask;
                total.* += nv;
                return true;
            }
            if (lseen.* == null) lseen.* = std.AutoHashMap(u64, void).init(alloc);
            const gop = try lseen.*.?.getOrPut(nv);
            if (gop.found_existing) return false;
            total.* += nv;
            return true;
        }
    }.call;

    for (buttons) |b| {
        const nv = b.apply(0);
        if (try addVal(nv, &seen_bits, &large_seen, &sum)) {
            f0[f0_len] = nv;
            f0_len += 1;
        }
    }

    for (f0[0..f0_len]) |v| {
        for (buttons) |b| {
            const nv = b.apply(v);
            if (try addVal(nv, &seen_bits, &large_seen, &sum)) {
                f1[f1_len] = nv;
                f1_len += 1;
            }
        }
    }

    for (f1[0..f1_len]) |v| {
        for (buttons) |b| {
            _ = try addVal(b.apply(v), &seen_bits, &large_seen, &sum);
        }
    }

    return @intCast(sum);
}

const AppendOp = struct {
    val: u16,
    pow10: u16,
    max_v: u16,
};

const MulOp = struct {
    m: u16,
    max_v: u16,
};

const ReplaceLUT = struct {
    hi: [100]u16,
    lo: [100]u16,
    lo_small: [100]u16,
    from_zero: bool,

    fn init(from: u8, to: u8) ReplaceLUT {
        var lut: ReplaceLUT = undefined;
        lut.from_zero = (from == 0);
        for (0..100) |x| {
            const d1: u8 = @intCast(x / 10);
            const d0: u8 = @intCast(x % 10);
            if (from == 0) {
                const r0: u16 = if (d0 == 0) to else d0;
                const r1_all: u16 = if (d1 == 0) to else d1;
                const r1_nl: u16 = d1; // if x >= 10, d1 > 0 anyway; if x < 10, d1 is leading
                lut.lo[x] = r1_all * 10 + r0;
                lut.lo_small[x] = r1_nl * 10 + r0;
                lut.hi[x] = (r1_nl * 10 + r0) * 100;
            } else {
                const r0: u16 = if (d0 == from) to else d0;
                const r1: u16 = if (d1 == from) to else d1;
                const v: u16 = r1 * 10 + r0;
                lut.lo[x] = v;
                lut.lo_small[x] = v;
                lut.hi[x] = v * 100;
            }
        }
        return lut;
    }
};

const oct_lo: [64]u16 = blk: {
    var t: [64]u16 = undefined;
    for (0..64) |x| t[x] = @intCast((x & 7) + (x >> 3) * 10);
    break :blk t;
};

const oct_hi: [64]u16 = blk: {
    var t: [64]u16 = undefined;
    for (0..64) |x| t[x] = @intCast(((x & 7) + (x >> 3) * 10) * 100);
    break :blk t;
};

const BITSET_WORDS = 157; // 157 * 64 = 10048 >= 10000

inline fn setBit(bits: *[BITSET_WORDS]u64, v: u16) void {
    bits[v >> 6] |= @as(u64, 1) << @truncate(v);
}

inline fn compactEvenBits(x0: u64) u32 {
    var x = x0 & 0x5555555555555555;
    x = (x | (x >> 1)) & 0x3333333333333333;
    x = (x | (x >> 2)) & 0x0f0f0f0f0f0f0f0f;
    x = (x | (x >> 4)) & 0x00ff00ff00ff00ff;
    x = (x | (x >> 8)) & 0x0000ffff0000ffff;
    return @truncate(x | (x >> 16));
}

pub fn solve2(input: T) !usize {
    const buttons = input.slice();

    var appends: [32]AppendOp = undefined;
    var n_appends: usize = 0;
    var muls: [32]MulOp = undefined;
    var n_muls: usize = 0;
    var divs: [32]u64 = undefined;
    var n_divs: usize = 0;
    var reps: [32]ReplaceLUT = undefined;
    var n_reps: usize = 0;
    var rep_str: [32]Button = undefined;
    var n_rep_str: usize = 0;
    var has_oct = false;
    var has_bksp = false;
    var has_div2 = false;

    for (buttons) |b| {
        switch (b) {
            .append => |a| {
                if (a.val < 10000 and a.pow10 <= 10000) {
                    appends[n_appends] = .{
                        .val = @intCast(a.val),
                        .pow10 = @intCast(a.pow10),
                        .max_v = @intCast((9999 - a.val) / a.pow10),
                    };
                    n_appends += 1;
                }
            },
            .mul => |m| {
                if (m > 1 and m < 10000) {
                    muls[n_muls] = .{
                        .m = @intCast(m),
                        .max_v = @intCast(9999 / m),
                    };
                    n_muls += 1;
                }
            },
            .div => |d| {
                if (d == 2) {
                    has_div2 = true;
                } else if (d > 2 and d < 10000) {
                    divs[n_divs] = ((@as(u64, 1) << 32) + d - 1) / d;
                    n_divs += 1;
                }
            },
            .replace_digit => |r| {
                if (r.from != r.to) {
                    reps[n_reps] = ReplaceLUT.init(r.from, r.to);
                    n_reps += 1;
                }
            },
            .replace_str => {
                rep_str[n_rep_str] = b;
                n_rep_str += 1;
            },
            .oct => has_oct = true,
            .bksp => has_bksp = true,
        }
    }

    var seen: [BITSET_WORDS]u64 = @splat(0);
    var wave_bits: [BITSET_WORDS]u64 = @splat(0);
    var next_bits: [BITSET_WORDS]u64 = @splat(0);
    seen[0] = 1;
    wave_bits[0] = 1;

    var wave_buf: [10000]u16 = undefined;
    wave_buf[0] = 0;
    var wave_len: usize = 1;
    var sum: usize = 0;

    while (wave_len > 0) {
        const wave = wave_buf[0..wave_len];

        for (appends[0..n_appends]) |a| {
            const val = a.val;
            const pow10 = a.pow10;
            const max_v = a.max_v;
            for (wave) |v| {
                if (v > max_v) break;
                setBit(&next_bits, v * pow10 + val);
            }
        }

        for (muls[0..n_muls]) |m| {
            const mul = m.m;
            const max_v = m.max_v;
            for (wave) |v| {
                if (v > max_v) break;
                setBit(&next_bits, v * mul);
            }
        }

        if (has_div2) {
            for (0..78) |j| {
                const w0 = wave_bits[j * 2];
                const w1 = wave_bits[j * 2 + 1];
                const lo = compactEvenBits(w0 | (w0 >> 1));
                const hi = compactEvenBits(w1 | (w1 >> 1));
                next_bits[j] |= @as(u64, lo) | (@as(u64, hi) << 32);
            }
            const last = wave_bits[156];
            next_bits[78] |= @as(u64, compactEvenBits(last | (last >> 1)));
        }

        for (divs[0..n_divs]) |magic| {
            for (wave) |v| {
                const nv: u16 = @intCast((@as(u64, v) * magic) >> 32);
                setBit(&next_bits, nv);
            }
        }

        if (has_oct) {
            for (wave) |v| {
                if (v >= 4096) break;
                setBit(&next_bits, oct_hi[v >> 6] + oct_lo[v & 63]);
            }
        }

        if (has_bksp) {
            for (wave) |v| {
                setBit(&next_bits, v / 10);
            }
        }

        for (reps[0..n_reps]) |*r| {
            if (r.from_zero) {
                var idx: usize = 0;
                while (idx < wave.len and wave[idx] < 100) : (idx += 1) {
                    setBit(&next_bits, r.lo_small[wave[idx]]);
                }
                for (wave[idx..]) |v| {
                    const hi = v / 100;
                    const lo = v - hi * 100;
                    setBit(&next_bits, r.hi[hi] + r.lo[lo]);
                }
            } else {
                for (wave) |v| {
                    const hi = v / 100;
                    const lo = v - hi * 100;
                    setBit(&next_bits, r.hi[hi] + r.lo[lo]);
                }
            }
        }

        for (rep_str[0..n_rep_str]) |b| {
            for (wave) |v| {
                const nv = b.apply(v);
                if (nv < 10000) setBit(&next_bits, @intCast(nv));
            }
        }

        wave_len = 0;
        for (0..BITSET_WORDS) |w| {
            const fresh = next_bits[w] & ~seen[w];
            next_bits[w] = 0;
            wave_bits[w] = fresh;
            if (fresh == 0) continue;
            seen[w] |= fresh;
            const base: u16 = @intCast(w << 6);
            var bits = fresh;
            while (bits != 0) {
                const tz: u16 = @intCast(@ctz(bits));
                const nv = base + tz;
                wave_buf[wave_len] = nv;
                wave_len += 1;
                sum += nv;
                bits &= bits - 1;
            }
        }
    }

    return sum;
}

test "example" {
    const input =
        \\[9] [*9] [/2] [1->9] [oct] [bksp]
    ;
    const parsed = try parse(input);
    try std.testing.expectEqual(@as(usize, 4268), try solve1(parsed));
    try std.testing.expectEqual(@as(usize, 35332647), try solve2(parsed));
}
