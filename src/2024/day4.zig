const std = @import("std");
const aozig = @import("aozig");

pub var alloc: std.mem.Allocator = std.heap.page_allocator;

pub const Input = struct {
    data: []const u8,
    width: usize,
    height: usize,
    stride: usize,
};

pub fn parse(input: []const u8) !Input {
    var len = input.len;
    while (len > 0 and (input[len - 1] == '\n' or input[len - 1] == '\r')) len -= 1;
    if (len == 0) return .{ .data = input[0..0], .width = 0, .height = 0, .stride = 0 };

    var width: usize = 0;
    while (width < len and input[width] != '\n' and input[width] != '\r') : (width += 1) {}

    var stride = width;
    if (stride < len and input[stride] == '\r') stride += 1;
    if (stride < len and input[stride] == '\n') stride += 1;

    const height = if (stride == width) 1 else (len - width) / stride + 1;
    return .{
        .data = input[0..len],
        .width = width,
        .height = height,
        .stride = stride,
    };
}

const V32 = @Vector(32, u8);
const x_v: V32 = @splat('X');
const m_v: V32 = @splat('M');
const a_v: V32 = @splat('A');
const s_v: V32 = @splat('S');

inline fn countVec4(v0: V32, v1: V32, v2: V32, v3: V32) usize {
    const f = (v0 == x_v) & (v1 == m_v) & (v2 == a_v) & (v3 == s_v);
    const b = (v0 == s_v) & (v1 == a_v) & (v2 == m_v) & (v3 == x_v);
    return @popCount(@as(u32, @bitCast(f | b)));
}

inline fn isXmas4(c0: u8, c1: u8, c2: u8, c3: u8) bool {
    return (c0 == 'X' and c1 == 'M' and c2 == 'A' and c3 == 'S') or
        (c0 == 'S' and c1 == 'A' and c2 == 'M' and c3 == 'X');
}

pub fn solve1(parsed: Input) usize {
    const data = parsed.data;
    const width = parsed.width;
    const height = parsed.height;
    const stride = parsed.stride;
    var count: usize = 0;

    // Horizontal
    if (width >= 4) {
        const c_end = width - 3;
        for (0..height) |r| {
            const base = r * stride;
            var c: usize = 0;
            while (c + 32 <= c_end) : (c += 32) {
                const p = base + c;
                count += countVec4(
                    data[p..][0..32].*,
                    data[p + 1 ..][0..32].*,
                    data[p + 2 ..][0..32].*,
                    data[p + 3 ..][0..32].*,
                );
            }
            while (c < c_end) : (c += 1) {
                const p = base + c;
                count += @intFromBool(isXmas4(data[p], data[p + 1], data[p + 2], data[p + 3]));
            }
        }
    }

    if (height >= 4) {
        const s1 = stride;
        const s2 = stride * 2;
        const s3 = stride * 3;
        const r_end = height - 3;

        // Vertical
        for (0..r_end) |r| {
            const base = r * stride;
            var c: usize = 0;
            while (c + 32 <= width) : (c += 32) {
                const p = base + c;
                count += countVec4(
                    data[p..][0..32].*,
                    data[p + s1 ..][0..32].*,
                    data[p + s2 ..][0..32].*,
                    data[p + s3 ..][0..32].*,
                );
            }
            while (c < width) : (c += 1) {
                const p = base + c;
                count += @intFromBool(isXmas4(data[p], data[p + s1], data[p + s2], data[p + s3]));
            }
        }

        if (width >= 4) {
            // Diagonal down-right
            const c_end = width - 3;
            for (0..r_end) |r| {
                const base = r * stride;
                var c: usize = 0;
                while (c + 32 <= c_end) : (c += 32) {
                    const p = base + c;
                    count += countVec4(
                        data[p..][0..32].*,
                        data[p + s1 + 1 ..][0..32].*,
                        data[p + s2 + 2 ..][0..32].*,
                        data[p + s3 + 3 ..][0..32].*,
                    );
                }
                while (c < c_end) : (c += 1) {
                    const p = base + c;
                    count += @intFromBool(isXmas4(data[p], data[p + s1 + 1], data[p + s2 + 2], data[p + s3 + 3]));
                }
            }

            // Diagonal down-left
            for (0..r_end) |r| {
                const base = r * stride;
                var c: usize = 3;
                while (c + 32 <= width) : (c += 32) {
                    const p = base + c;
                    count += countVec4(
                        data[p..][0..32].*,
                        data[p + s1 - 1 ..][0..32].*,
                        data[p + s2 - 2 ..][0..32].*,
                        data[p + s3 - 3 ..][0..32].*,
                    );
                }
                while (c < width) : (c += 1) {
                    const p = base + c;
                    count += @intFromBool(isXmas4(data[p], data[p + s1 - 1], data[p + s2 - 2], data[p + s3 - 3]));
                }
            }
        }
    }

    return count;
}

pub fn solve2(parsed: Input) usize {
    const data = parsed.data;
    const width = parsed.width;
    const height = parsed.height;
    const stride = parsed.stride;
    if (width < 3 or height < 3) return 0;

    var count: usize = 0;
    const ms_xor_scalar: u8 = 'M' ^ 'S';
    const ms_xor: V32 = @splat(ms_xor_scalar);

    for (1..height - 1) |r| {
        const up = (r - 1) * stride;
        const mid = r * stride;
        const dn = (r + 1) * stride;
        var c: usize = 1;
        while (c + 32 <= width - 1) : (c += 32) {
            const center: V32 = data[mid + c ..][0..32].*;
            const tl: V32 = data[up + c - 1 ..][0..32].*;
            const tr: V32 = data[up + c + 1 ..][0..32].*;
            const bl: V32 = data[dn + c - 1 ..][0..32].*;
            const br: V32 = data[dn + c + 1 ..][0..32].*;
            const ok = (center == a_v) &
                ((tl ^ br) == ms_xor) & ((tr ^ bl) == ms_xor) &
                ((tl == m_v) | (tl == s_v)) & ((tr == m_v) | (tr == s_v));
            count += @popCount(@as(u32, @bitCast(ok)));
        }
        while (c < width - 1) : (c += 1) {
            if (data[mid + c] == 'A') {
                const tl = data[up + c - 1];
                const tr = data[up + c + 1];
                const bl = data[dn + c - 1];
                const br = data[dn + c + 1];
                if ((tl ^ br) == ms_xor_scalar and (tr ^ bl) == ms_xor_scalar and
                    (tl == 'M' or tl == 'S') and (tr == 'M' or tr == 'S'))
                {
                    count += 1;
                }
            }
        }
    }

    return count;
}

test "example" {
    const input =
        \\MMMSXXMASM
        \\MSAMXMSMSA
        \\AMXSXMAAMM
        \\MSAMASMSMX
        \\XMASAMXAMM
        \\XXAMMXXAMA
        \\SMSMSASXSS
        \\SAXAMASAAA
        \\MAMMMXMMMM
        \\MXMXAXMASX
    ;
    const parsed = try parse(input);
    try std.testing.expectEqual(@as(usize, 18), solve1(parsed));
    try std.testing.expectEqual(@as(usize, 9), solve2(parsed));
}
