const std = @import("std");
const aozig = @import("aozig");

pub var alloc: std.mem.Allocator = std.heap.page_allocator;

const T = []const u8;

pub fn parse(input: []const u8) !T {
    return input;
}

/// For each difference d in 1..64, bit (p - 1) is set iff p divides d.
const div_mask: [64]u64 = blk: {
    @setEvalBranchQuota(5000);
    var table: [64]u64 = @splat(0);
    for (1..64) |d| {
        var m: u64 = 0;
        for (1..d + 1) |p| {
            if (d % p == 0) {
                m |= @as(u64, 1) << @intCast(p - 1);
            }
        }
        table[d] = m;
    }
    break :blk table;
};

/// Smallest positive integer not dividing d, for d in 1..64.
const min_non_div: [64]u8 = blk: {
    var table: [64]u8 = @splat(1);
    for (1..64) |d| {
        table[d] = @intCast(@ctz(~div_mask[d]) + 1);
    }
    break :blk table;
};

const PlaneWord = struct {
    k: u64,
    b0: u64,
    b1: u64,
    b2: u64,
};

inline fn packMask(v: @Vector(32, u8), comptime shift: u3) u32 {
    const shifted: @Vector(32, i8) = @bitCast(v << @splat(shift));
    return @bitCast(shifted < @as(@Vector(32, i8), @splat(0)));
}

inline fn eqMask(v: @Vector(32, u8), comptime byte: u8) u32 {
    return @bitCast(v == @as(@Vector(32, u8), @splat(byte)));
}

inline fn packWord(ptr: [*]const u8) PlaneWord {
    const lo: @Vector(32, u8) = ptr[0..32].*;
    const hi: @Vector(32, u8) = ptr[32..64].*;
    return .{
        .k = @as(u64, packMask(lo, 1)) | (@as(u64, packMask(hi, 1)) << 32),
        .b0 = @as(u64, packMask(lo, 5)) | (@as(u64, packMask(hi, 5)) << 32),
        .b1 = @as(u64, packMask(lo, 4)) | (@as(u64, packMask(hi, 4)) << 32),
        .b2 = @as(u64, packMask(lo, 3)) | (@as(u64, packMask(hi, 3)) << 32),
    };
}

inline fn funnelShr(lo: u64, hi: u64, bit_off: u6) u64 {
    const pair: u128 = @as(u128, lo) | (@as(u128, hi) << 64);
    return @truncate(pair >> bit_off);
}

/// Exact shortest period of a barcode (no whitespace) using 4-bitplane shifts.
/// Period p is valid iff no multiple d = m*p < n has any i where s[i] and s[i+d]
/// are both known and distinct.
fn minPeriodBitplanes(buf: []const u8, n: usize) !usize {
    if (n == 0) return 0;
    const num_words = (n + 63) / 64;
    const words_needed = num_words + 2;

    var stack_words: [516]PlaneWord = undefined;
    const heap_words = if (words_needed > stack_words.len)
        try alloc.alloc(PlaneWord, words_needed)
    else
        null;
    defer if (heap_words) |hw| alloc.free(hw);

    const words: []PlaneWord = if (heap_words) |hw| hw else stack_words[0..words_needed];
    for (0..num_words) |w| {
        words[w] = packWord(buf.ptr + w * 64);
    }
    words[num_words] = .{ .k = 0, .b0 = 0, .b1 = 0, .b2 = 0 };
    words[num_words + 1] = .{ .k = 0, .b0 = 0, .b1 = 0, .b2 = 0 };

    period_loop: for (1..n + 1) |p| {
        var d = p;
        while (d < n) : (d += p) {
            const ws = d >> 6;
            const bs: u6 = @intCast(d & 63);
            const limit = num_words - ws;
            for (0..limit) |w| {
                const a = words[w];
                const lo = words[w + ws];
                const hi = words[w + ws + 1];
                const k = a.k & funnelShr(lo.k, hi.k, bs);
                if (k != 0) {
                    const diff = (a.b0 ^ funnelShr(lo.b0, hi.b0, bs)) |
                        (a.b1 ^ funnelShr(lo.b1, hi.b1, bs)) |
                        (a.b2 ^ funnelShr(lo.b2, hi.b2, bs));
                    if ((k & diff) != 0) continue :period_loop;
                }
            }
        }
        return p;
    }
    return n;
}

inline fn solveShortLine(line: [*]const u8, km: u64) usize {
    if (km & (km -% 1) == 0) return 1;

    const p0: u8 = @intCast(@ctz(km));
    var m = km & (km - 1);
    const p1: u8 = @intCast(@ctz(m));
    m &= m - 1;

    const c0 = line[p0];
    const c1 = line[p1];
    if (m == 0) {
        return if (c0 == c1) 1 else min_non_div[p1 - p0];
    }

    var kpos: [64]u8 = undefined;
    var kcol: [64]u8 = undefined;
    kpos[0] = p0;
    kcol[0] = c0;
    kpos[1] = p1;
    kcol[1] = c1;
    var bad: u64 = if (c0 != c1) div_mask[p1 - p0] else 0;
    var k: usize = 2;

    while (m != 0) : (m &= m - 1) {
        const p: u8 = @intCast(@ctz(m));
        const c = line[p];
        for (0..k) |j| {
            bad |= if (kcol[j] != c) div_mask[p - kpos[j]] else 0;
        }
        kpos[k] = p;
        kcol[k] = c;
        k += 1;
    }
    return @as(usize, @ctz(~bad)) + 1;
}

fn solveAnyLine(raw: []const u8) !usize {
    var end = raw.len;
    while (end > 0 and (raw[end - 1] == '\r' or raw[end - 1] == ' ' or raw[end - 1] == '\t')) : (end -= 1) {}
    if (end == 0) return 0;
    const line = raw[0..end];
    if (line.len <= 64) {
        var km: u64 = 0;
        for (line, 0..) |c, idx| {
            if (c > '?') {
                km |= @as(u64, 1) << @intCast(idx);
            }
        }
        return solveShortLine(line.ptr, km);
    }
    const padded = ((line.len + 63) / 64) * 64;
    const buf = try alloc.alloc(u8, padded);
    defer alloc.free(buf);
    @memcpy(buf[0..line.len], line);
    @memset(buf[line.len..padded], 0);
    return minPeriodBitplanes(buf, line.len);
}

pub fn solve1(input: T) !usize {
    var total: usize = 0;
    var line_start: usize = 0;
    var base: usize = 0;

    while (base + 64 <= input.len) : (base += 64) {
        const lo: @Vector(32, u8) = input.ptr[base..][0..32].*;
        const hi: @Vector(32, u8) = input.ptr[base + 32 ..][0..32].*;
        var nl_mask: u64 = @as(u64, eqMask(lo, '\n')) | (@as(u64, eqMask(hi, '\n')) << 32);
        const known_mask: u64 = @as(u64, packMask(lo, 1)) | (@as(u64, packMask(hi, 1)) << 32);

        while (nl_mask != 0) : (nl_mask &= nl_mask - 1) {
            const nl_pos: usize = @ctz(nl_mask);
            const line_end = base + nl_pos;
            if (line_start >= base) {
                var len = line_end - line_start;
                if (len > 0 and input[line_end - 1] == '\r') len -= 1;
                if (len > 0) {
                    const off: u6 = @intCast(line_start - base);
                    const mask = (@as(u64, 1) << @intCast(len)) - 1;
                    const km = (known_mask >> off) & mask;
                    total += solveShortLine(input.ptr + line_start, km);
                }
            } else {
                total += try solveAnyLine(input[line_start..line_end]);
            }
            line_start = line_end + 1;
        }
    }

    // Handle remaining tail lines
    var it = std.mem.splitScalar(u8, input[line_start..], '\n');
    while (it.next()) |line| {
        total += try solveAnyLine(line);
    }
    return total;
}

pub fn solve2(input: T) !usize {
    const max_padded = ((input.len + 64) / 64) * 64 + 64;
    var stack_buf: [32768]u8 = undefined;
    const heap_buf = if (max_padded > stack_buf.len)
        try alloc.alloc(u8, max_padded)
    else
        null;
    defer if (heap_buf) |hb| alloc.free(hb);

    const buf: []u8 = if (heap_buf) |hb| hb else stack_buf[0..max_padded];
    var len: usize = 0;
    for (input) |c| {
        buf[len] = c;
        len += @intFromBool(c >= '?');
    }
    if (len == 0) return 0;

    const padded = ((len + 63) / 64) * 64;
    @memset(buf[len..padded], 0);
    return minPeriodBitplanes(buf[0..padded], len);
}

test "example" {
    const input1 =
        \\rgbrgbrgbr
        \\?rv
        \\o??v???y
        \\??bg?v??
        \\??b?????
        \\???
    ;
    try std.testing.expectEqual(@as(usize, 16), try solve1(try parse(input1)));

    const input2 =
        \\rro??
        \\?g
        \\?g???
        \\??r?????
        \\??g?
        \\??
        \\yy?v?o
        \\???v
        \\b?g??
        \\?y??v?or
        \\????r?o
        \\??
        \\?????
        \\?r??v?r
    ;
    try std.testing.expectEqual(@as(usize, 16), try solve2(try parse(input2)));
    try std.testing.expectEqual(@as(usize, 5), try solve2(try parse("o??v???y")));
    try std.testing.expectEqual(@as(usize, 1), try solve2(try parse("???")));
    try std.testing.expectEqual(@as(usize, 1), try solve2(try parse("??b?????")));
    try std.testing.expectEqual(@as(usize, 0), try solve1(try parse("")));
    try std.testing.expectEqual(@as(usize, 0), try solve2(try parse("")));

    // Boundary crossing (>64 bytes total) and CRLF endings in solve1
    const crlf = "rgbrgbrgbr\r\n?rv\r\no??v???y\r\n??bg?v??\r\n??b?????\r\n???\r\n" ++
        "rgbrgbrgbr\r\n?rv\r\no??v???y\r\n??bg?v??\r\n??b?????\r\n???\r\n";
    try std.testing.expectEqual(@as(usize, 32), try solve1(try parse(crlf)));

    // Single line > 64 bytes in solve1 (uses bitplane fallback)
    const long_line = "rro???g?g?????r???????g???yy?v?o???vb?g???y??v?or????r?o????????r??v?r";
    try std.testing.expect(long_line.len > 64);
    try std.testing.expectEqual(@as(usize, 16), try solve1(try parse(long_line)));
}
