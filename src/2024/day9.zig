const std = @import("std");
const aozig = @import("aozig");

pub var alloc: std.mem.Allocator = std.heap.page_allocator;

const T = []const u8;
const V32 = @Vector(32, u8);
const tri = [10]u64{ 0, 0, 1, 3, 6, 10, 15, 21, 28, 36 };

pub fn parse(input: []const u8) !T {
    return std.mem.trimEnd(u8, input, " \r\n\t");
}

pub fn solve1(digits: T) u64 {
    if (digits.len == 0) return 0;
    var left: usize = 0;
    var right: usize = (digits.len - 1) & ~@as(usize, 1);
    var right_rem: u64 = digits[right] - '0';
    var pos: u64 = 0;
    var sum: u64 = 0;

    while (left < right) {
        const fl: u64 = digits[left] - '0';
        sum += @as(u64, left >> 1) * (fl * pos + tri[fl]);
        pos += fl;

        var gap: u64 = digits[left + 1] - '0';
        while (gap > 0) {
            if (right_rem == 0) {
                right -= 2;
                if (left >= right) break;
                right_rem = digits[right] - '0';
            }
            const take = @min(gap, right_rem);
            sum += @as(u64, right >> 1) * (take * pos + tri[take]);
            pos += take;
            gap -= take;
            right_rem -= take;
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
    const rem_len = n_gaps + 32;

    var stack_rem: [10048]u8 align(32) = undefined;
    var stack_gpos: [10016]u32 = undefined;
    var stack_fpos: [10016]u32 = undefined;

    const rem: []u8 = if (rem_len <= stack_rem.len) stack_rem[0..rem_len] else try alloc.alloc(u8, rem_len);
    const gap_pos: []u32 = if (n_gaps <= stack_gpos.len) stack_gpos[0..n_gaps] else try alloc.alloc(u32, n_gaps);
    const file_pos: []u32 = if (n_files <= stack_fpos.len) stack_fpos[0..n_files] else try alloc.alloc(u32, n_files);

    var pos: u32 = 0;
    const dp = digits.ptr;
    for (0..n_gaps) |i| {
        file_pos[i] = pos;
        const fl: u32 = dp[2 * i] - '0';
        pos += fl;
        gap_pos[i] = pos;
        const gl: u8 = dp[2 * i + 1] - '0';
        rem[i] = gl;
        pos += gl;
    }
    if (n_files > n_gaps) {
        file_pos[n_gaps] = pos;
    }
    @memset(rem[n_gaps..rem_len], 0);

    var head: [10]usize = @splat(0);
    var min_imp: u8 = 10;
    var sum: u64 = 0;

    var f: usize = n_files;
    while (f > 1) {
        f -= 1;
        const s: u8 = dp[2 * f] - '0';
        var fpos: u64 = file_pos[f];
        if (s < min_imp) {
            var k: usize = head[s];
            const sv: V32 = @splat(s);
            while (k < f) {
                const chunk: V32 = rem[k..][0..32].*;
                const mask: u32 = @bitCast(chunk >= sv);
                if (mask != 0) {
                    k += @ctz(mask);
                    break;
                }
                k += 32;
            }
            if (k < f) {
                head[s] = k;
                var sz: usize = s + 1;
                while (sz < min_imp and head[sz] < k) : (sz += 1) {
                    head[sz] = k;
                }
                fpos = gap_pos[k];
                gap_pos[k] += s;
                rem[k] -= s;
            } else {
                min_imp = s;
            }
        }
        sum += @as(u64, f) * (@as(u64, s) * fpos + tri[s]);
    }
    return sum;
}

test "example" {
    const input = "2333133121414131402\n";
    const parsed = try parse(input);
    try std.testing.expectEqual(@as(u64, 1928), solve1(parsed));
    try std.testing.expectEqual(@as(u64, 2858), try solve2(parsed));
}
