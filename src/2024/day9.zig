const std = @import("std");
const aozig = @import("aozig");

pub var alloc: std.mem.Allocator = std.heap.page_allocator;

const T = []const u8;
const V32 = @Vector(32, u8);
const V32i = @Vector(32, i8);
const tri = [10]u64{ 0, 0, 1, 3, 6, 10, 15, 21, 28, 36 };

const sub_lut32: [32]V32i = blk: {
    @setEvalBranchQuota(5000);
    var t: [32]V32i = undefined;
    for (0..32) |j| {
        var arr: [32]i8 = @splat(0);
        arr[j] = -1;
        t[j] = arr;
    }
    break :blk t;
};

pub fn parse(input: []const u8) !T {
    return std.mem.trimEnd(u8, input, " \r\n\t");
}

pub fn solve1(digits: T) u64 {
    if (digits.len == 0) return 0;
    const dp = digits.ptr;
    var left: usize = 0;
    var right: usize = (digits.len - 1) & ~@as(usize, 1);
    var right_rem: u64 = dp[right] - '0';
    var pos: u64 = 0;
    var sum: u64 = 0;

    while (left + 32 < right) {
        const fl: u64 = dp[left] - '0';
        sum += @as(u64, left >> 1) * (fl * pos + tri[fl]);
        pos += fl;
        var gap: u64 = dp[left + 1] - '0';
        while (gap > right_rem) {
            sum += @as(u64, right >> 1) * (right_rem * pos + tri[right_rem]);
            pos += right_rem;
            gap -= right_rem;
            right -= 2;
            right_rem = dp[right] - '0';
        }
        sum += @as(u64, right >> 1) * (gap * pos + tri[gap]);
        pos += gap;
        right_rem -= gap;
        left += 2;
    }

    while (left < right) {
        const fl: u64 = dp[left] - '0';
        sum += @as(u64, left >> 1) * (fl * pos + tri[fl]);
        pos += fl;
        var gap: u64 = dp[left + 1] - '0';
        while (gap > right_rem) {
            sum += @as(u64, right >> 1) * (right_rem * pos + tri[right_rem]);
            pos += right_rem;
            gap -= right_rem;
            right -= 2;
            if (left >= right) {
                right_rem = 0;
                break;
            }
            right_rem = dp[right] - '0';
        }
        if (left < right) {
            sum += @as(u64, right >> 1) * (gap * pos + tri[gap]);
            pos += gap;
            right_rem -= gap;
        }
        left += 2;
    }
    if (left == right and right_rem > 0) {
        sum += @as(u64, right >> 1) * (right_rem * pos + tri[right_rem]);
    }
    return sum;
}

pub fn solve2(digits: T) !u64 {
    if (digits.len == 0) return 0;
    const n_files: usize = (digits.len + 1) / 2;
    const n_gaps: usize = digits.len / 2;
    const n_blocks: usize = (n_gaps + 31) >> 5;
    if (n_gaps == 0) return 0;

    var stack_rem: [320]V32i align(32) = undefined;
    var stack_gpos: [10016]u32 align(32) = undefined;
    var stack_fpos: [10016]u32 align(32) = undefined;
    var stack_fl: [10016]u8 align(32) = undefined;

    const rem: []V32i = if (n_blocks <= stack_rem.len) stack_rem[0..n_blocks] else try alloc.alignedAlloc(V32i, .@"32", n_blocks);
    const gap_pos: []u32 = if (n_gaps <= stack_gpos.len) stack_gpos[0..n_gaps] else try alloc.alignedAlloc(u32, .@"32", n_gaps);
    const file_pos: []u32 = if (n_files <= stack_fpos.len) stack_fpos[0..n_files] else try alloc.alignedAlloc(u32, .@"32", n_files);
    const fl_arr: []u8 = if (n_files <= stack_fl.len) stack_fl[0..n_files] else try alloc.alignedAlloc(u8, .@"32", n_files);
    const rem_i8: [*]i8 = @ptrCast(rem.ptr);

    const dp = digits.ptr;
    var pos: u32 = 0;
    var i: usize = 0;
    const zero_char: V32 = @splat('0');
    const V16u16 = @Vector(16, u16);
    const V16u32 = @Vector(16, u32);
    const even_mask = [16]i32{ 0, 2, 4, 6, 8, 10, 12, 14, 16, 18, 20, 22, 24, 26, 28, 30 };
    const odd_mask = [16]i32{ 1, 3, 5, 7, 9, 11, 13, 15, 17, 19, 21, 23, 25, 27, 29, 31 };
    const zero16: V16u16 = @splat(0);

    while (i + 16 <= n_gaps) : (i += 16) {
        const raw: V32 = dp[2 * i ..][0..32].* - zero_char;
        const fl_u8: @Vector(16, u8) = @shuffle(u8, raw, undefined, even_mask);
        const gl_u8: @Vector(16, u8) = @shuffle(u8, raw, undefined, odd_mask);
        fl_arr[i..][0..16].* = fl_u8;
        rem_i8[i..][0..16].* = @bitCast(gl_u8);
        const fl16: V16u16 = fl_u8;
        const gl16: V16u16 = gl_u8;
        var psum: V16u16 = fl16 + gl16;
        const chunk_total: u32 = @reduce(.Add, psum);
        psum += @shuffle(u16, psum, zero16, [16]i32{ -1, 0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14 });
        psum += @shuffle(u16, psum, zero16, [16]i32{ -1, -1, 0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13 });
        psum += @shuffle(u16, psum, zero16, [16]i32{ -1, -1, -1, -1, 0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11 });
        psum += @shuffle(u16, psum, zero16, [16]i32{ -1, -1, -1, -1, -1, -1, -1, -1, 0, 1, 2, 3, 4, 5, 6, 7 });
        const fp16: V16u16 = psum - (fl16 + gl16);
        const g16: V16u16 = psum - gl16;
        const pvec: V16u32 = @splat(pos);
        file_pos[i..][0..16].* = @as(V16u32, fp16) + pvec;
        gap_pos[i..][0..16].* = @as(V16u32, g16) + pvec;
        pos += chunk_total;
    }
    while (i < n_gaps) : (i += 1) {
        file_pos[i] = pos;
        const fl = dp[2 * i] - '0';
        fl_arr[i] = fl;
        pos += fl;
        gap_pos[i] = pos;
        const gl: u8 = dp[2 * i + 1] - '0';
        rem_i8[i] = @intCast(gl);
        pos += gl;
    }
    if (n_files > n_gaps) {
        file_pos[n_gaps] = pos;
        fl_arr[n_gaps] = dp[2 * n_gaps] - '0';
    }
    @memset(rem_i8[n_gaps .. n_blocks * 32], 0);

    var head: [11]usize = @splat(0);
    head[10] = 0xFFFF_FFFF;
    var min_imp: u8 = 10;
    var sum2: u64 = 0;
    var f: usize = n_files;

    // Phase 1: min_imp == 10 (all files moving)
    while (f > 1) {
        f -= 1;
        const s: u8 = fl_arr[f];
        if (s == 0) continue;
        const k0: usize = head[s];
        var b: usize = k0 >> 5;
        const max_b: usize = (f + 31) >> 5;
        const sv: V32i = @splat(@as(i8, @intCast(s)) - 1);
        var hit_chunk: V32i = undefined;
        var k: usize = f;

        if (b < max_b) {
            hit_chunk = rem[b];
            const raw_m: u32 = @bitCast(hit_chunk > sv);
            const sh: u5 = @intCast(k0 & 31);
            const shifted = raw_m >> sh;
            if (shifted != 0) {
                k = k0 + @ctz(shifted);
            } else {
                b += 1;
                while (b < max_b) : (b += 1) {
                    hit_chunk = rem[b];
                    const m: u32 = @bitCast(hit_chunk > sv);
                    if (m != 0) {
                        k = (b << 5) + @ctz(m);
                        break;
                    }
                }
            }
        }

        if (k < f) {
            head[s] = k;
            var sz: usize = s + 1;
            while (head[sz] < k) : (sz += 1) head[sz] = k;
            const fpos: u64 = gap_pos[k];
            gap_pos[k] = @intCast(fpos + s);
            const s_vec: V32i = @splat(@intCast(s));
            rem[b] = hit_chunk - (sub_lut32[k & 31] & s_vec);
            sum2 += @as(u64, f) * @as(u64, s) * (2 * fpos + s -% 1);
        } else {
            min_imp = s;
            const fpos: u64 = file_pos[f];
            sum2 += @as(u64, f) * @as(u64, s) * (2 * fpos + s -% 1);
            break;
        }
    }

    // Phase 2: min_imp < 10
    while (f > 1) {
        f -= 1;
        const s: u8 = fl_arr[f];
        var fpos: u64 = file_pos[f];
        if (s > 0 and s < min_imp) {
            const k0: usize = head[s];
            var b: usize = k0 >> 5;
            const max_b: usize = (f + 31) >> 5;
            const sv: V32i = @splat(@as(i8, @intCast(s)) - 1);
            var hit_chunk: V32i = undefined;
            var k: usize = f;

            if (b < max_b) {
                hit_chunk = rem[b];
                const raw_m: u32 = @bitCast(hit_chunk > sv);
                const sh: u5 = @intCast(k0 & 31);
                const shifted = raw_m >> sh;
                if (shifted != 0) {
                    k = k0 + @ctz(shifted);
                } else {
                    b += 1;
                    while (b < max_b) : (b += 1) {
                        hit_chunk = rem[b];
                        const m: u32 = @bitCast(hit_chunk > sv);
                        if (m != 0) {
                            k = (b << 5) + @ctz(m);
                            break;
                        }
                    }
                }
            }

            if (k < f) {
                head[s] = k;
                var sz: usize = s + 1;
                while (head[sz] < k) : (sz += 1) head[sz] = k;
                fpos = gap_pos[k];
                gap_pos[k] += s;
                const s_vec: V32i = @splat(@intCast(s));
                rem[b] = hit_chunk - (sub_lut32[k & 31] & s_vec);
            } else {
                min_imp = s;
                if (min_imp <= 1) {
                    sum2 += @as(u64, f) * @as(u64, s) * (2 * fpos + s -% 1);
                    break;
                }
            }
        }
        sum2 += @as(u64, f) * @as(u64, s) * (2 * fpos + s -% 1);
    }

    var sum = sum2 >> 1;
    if (f > 1) {
        const V8u64 = @Vector(8, u64);
        var sv: V8u64 = @splat(0);
        var iv: V8u64 = .{ 0, 1, 2, 3, 4, 5, 6, 7 };
        const step: V8u64 = @splat(8);
        var j: usize = 0;
        while (j + 8 <= f) : (j += 8) {
            const fl64: V8u64 = @as(@Vector(8, u8), fl_arr[j..][0..8].*);
            const fp64: V8u64 = @as(@Vector(8, u32), file_pos[j..][0..8].*);
            const tr64: V8u64 = (fl64 *% (fl64 -% @as(V8u64, @splat(1)))) >> @splat(1);
            sv +%= iv * (fl64 * fp64 + tr64);
            iv +%= step;
        }
        sum += @reduce(.Add, sv);
        while (j < f) : (j += 1) {
            const s: u64 = fl_arr[j];
            sum += @as(u64, j) * (s * file_pos[j] + tri[s]);
        }
    }
    return sum;
}

test "example" {
    const input = "2333133121414131402\n";
    const parsed = try parse(input);
    try std.testing.expectEqual(@as(u64, 1928), solve1(parsed));
    try std.testing.expectEqual(@as(u64, 2858), try solve2(parsed));
}
