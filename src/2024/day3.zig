const std = @import("std");
const aozig = @import("aozig");

pub var alloc: std.mem.Allocator = std.heap.page_allocator;

pub fn parse(input: []const u8) ![]const u8 {
    return input;
}

const MulResult = struct {
    val: u64,
    end: usize,
};

const mul_magic: u32 = std.mem.readInt(u32, "mul(", .little);

inline fn parseMul(input: []const u8, pos: usize) ?MulResult {
    if (pos + 8 > input.len) return null;
    if (std.mem.readInt(u32, input[pos..][0..4], .little) != mul_magic) return null;

    var j = pos + 4;
    const d0 = input[j] -% '0';
    if (d0 > 9) return null;
    var x: u64 = d0;
    j += 1;

    if (j >= input.len) return null;
    const d1 = input[j] -% '0';
    if (d1 <= 9) {
        x = x * 10 + d1;
        j += 1;
        if (j >= input.len) return null;
        const d2 = input[j] -% '0';
        if (d2 <= 9) {
            x = x * 10 + d2;
            j += 1;
            if (j >= input.len) return null;
        }
    }

    if (input[j] != ',') return null;
    j += 1;
    if (j >= input.len) return null;

    const e0 = input[j] -% '0';
    if (e0 > 9) return null;
    var y: u64 = e0;
    j += 1;

    if (j >= input.len) return null;
    const e1 = input[j] -% '0';
    if (e1 <= 9) {
        y = y * 10 + e1;
        j += 1;
        if (j >= input.len) return null;
        const e2 = input[j] -% '0';
        if (e2 <= 9) {
            y = y * 10 + e2;
            j += 1;
            if (j >= input.len) return null;
        }
    }

    if (input[j] != ')') return null;
    return .{ .val = x * y, .end = j + 1 };
}

pub fn solve1(input: []const u8) u64 {
    var sum: u64 = 0;
    var i: usize = 0;
    const m_vec: @Vector(32, u8) = @splat('m');
    while (i + 32 <= input.len) {
        const chunk: @Vector(32, u8) = input[i..][0..32].*;
        var mask: u32 = @bitCast(chunk == m_vec);
        while (mask != 0) {
            const bit = @ctz(mask);
            const pos = i + bit;
            if (parseMul(input, pos)) |res| {
                sum += res.val;
                if (res.end >= i + 32) {
                    i = res.end;
                    break;
                }
                const shift: u5 = @intCast(res.end - i);
                mask &= (~@as(u32, 0)) << shift;
            } else {
                mask &= mask - 1;
            }
        } else {
            i += 32;
        }
    }
    while (i + 8 <= input.len) {
        if (input[i] == 'm') {
            if (parseMul(input, i)) |res| {
                sum += res.val;
                i = res.end;
                continue;
            }
        }
        i += 1;
    }
    return sum;
}

const do_magic: u32 = std.mem.readInt(u32, "do()", .little);

pub fn solve2(input: []const u8) u64 {
    var sum: u64 = 0;
    var i: usize = 0;
    var enabled = true;
    const m_vec: @Vector(32, u8) = @splat('m');
    const d_vec: @Vector(32, u8) = @splat('d');

    while (i + 32 <= input.len) {
        if (enabled) {
            const chunk: @Vector(32, u8) = input[i..][0..32].*;
            var mask: u32 = @bitCast((chunk == m_vec) | (chunk == d_vec));
            while (mask != 0) {
                const bit = @ctz(mask);
                const pos = i + bit;
                if (input[pos] == 'm') {
                    if (parseMul(input, pos)) |res| {
                        sum += res.val;
                        if (res.end >= i + 32) {
                            i = res.end;
                            break;
                        }
                        const shift: u5 = @intCast(res.end - i);
                        mask &= (~@as(u32, 0)) << shift;
                        continue;
                    }
                } else {
                    if (pos + 7 <= input.len and std.mem.eql(u8, input[pos..][0..7], "don't()")) {
                        enabled = false;
                        i = pos + 7;
                        break;
                    }
                }
                mask &= mask - 1;
            } else {
                i += 32;
            }
        } else {
            const chunk: @Vector(32, u8) = input[i..][0..32].*;
            var mask: u32 = @bitCast(chunk == d_vec);
            while (mask != 0) {
                const bit = @ctz(mask);
                const pos = i + bit;
                if (pos + 4 <= input.len and std.mem.readInt(u32, input[pos..][0..4], .little) == do_magic) {
                    enabled = true;
                    i = pos + 4;
                    break;
                }
                mask &= mask - 1;
            } else {
                i += 32;
            }
        }
    }

    while (i + 4 <= input.len) {
        if (enabled) {
            if (input[i] == 'm') {
                if (parseMul(input, i)) |res| {
                    sum += res.val;
                    i = res.end;
                    continue;
                }
            } else if (i + 7 <= input.len and std.mem.eql(u8, input[i..][0..7], "don't()")) {
                enabled = false;
                i += 7;
                continue;
            }
        } else {
            if (std.mem.readInt(u32, input[i..][0..4], .little) == do_magic) {
                enabled = true;
                i += 4;
                continue;
            }
        }
        i += 1;
    }

    return sum;
}

test "example" {
    const input1 = "xmul(2,4)%&mul[3,7]!@^do_not_mul(5,5)+mul(32,64]then(mul(11,8)mul(8,5))";
    try std.testing.expectEqual(@as(u64, 161), solve1(try parse(input1)));

    const input2 = "xmul(2,4)&mul[3,7]!^don't()_mul(5,5)+mul(32,64](mul(11,8)undo()?mul(8,5))";
    try std.testing.expectEqual(@as(u64, 48), solve2(try parse(input2)));
}
