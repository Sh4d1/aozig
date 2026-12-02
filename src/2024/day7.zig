const std = @import("std");

pub var alloc: std.mem.Allocator = std.heap.page_allocator;

const Eq = struct {
    target: u64,
    start: u32,
    len: u16,
};

const Input = struct {
    eqs: []Eq,
    nums: []u16,
};

const T = Input;

inline fn parseU64(input: []const u8, i: *usize) u64 {
    var v: u64 = 0;
    var idx = i.*;
    while (idx < input.len) {
        const d = input[idx] -% '0';
        if (d > 9) break;
        v = v * 10 + d;
        idx += 1;
    }
    i.* = idx;
    return v;
}

inline fn parseU16(input: []const u8, i: *usize) u16 {
    var v: u16 = 0;
    var idx = i.*;
    while (idx < input.len) {
        const d = input[idx] -% '0';
        if (d > 9) break;
        v = v * 10 + d;
        idx += 1;
    }
    i.* = idx;
    return v;
}

pub fn parse(input: []const u8) !T {
    const eq_cap = @max(@as(usize, 64), input.len / 12 + 16);
    const num_cap = @max(@as(usize, 128), input.len / 2 + 16);
    var eqs = try alloc.alloc(Eq, eq_cap);
    var nums = try alloc.alloc(u16, num_cap);
    var n_eqs: usize = 0;
    var n_nums: usize = 0;

    var i: usize = 0;
    while (i < input.len) {
        while (i < input.len and (input[i] == '\n' or input[i] == '\r' or input[i] == ' ')) : (i += 1) {}
        if (i >= input.len) break;

        const target = parseU64(input, &i);
        if (i >= input.len or input[i] != ':') return error.InvalidInput;
        i += 1;

        const start: u32 = @intCast(n_nums);
        while (i < input.len and input[i] != '\n' and input[i] != '\r') {
            if (input[i] == ' ') {
                i += 1;
                continue;
            }
            if (n_nums == nums.len) {
                const next = try alloc.alloc(u16, nums.len * 2);
                @memcpy(next[0..n_nums], nums);
                nums = next;
            }
            nums[n_nums] = parseU16(input, &i);
            n_nums += 1;
        }
        const len: u16 = @intCast(n_nums - start);
        if (len == 0) return error.InvalidInput;
        if (n_eqs == eqs.len) {
            const next = try alloc.alloc(Eq, eqs.len * 2);
            @memcpy(next[0..n_eqs], eqs);
            eqs = next;
        }
        eqs[n_eqs] = .{
            .target = target,
            .start = start,
            .len = len,
        };
        n_eqs += 1;
    }

    return .{
        .eqs = eqs[0..n_eqs],
        .nums = nums[0..n_nums],
    };
}

fn canMake1U32(nums: []const u16, idx: usize, rem: u32) bool {
    if (idx == 0) return rem == nums[0];
    if (idx == 1) {
        const n0: u32 = nums[0];
        const n1: u32 = nums[1];
        return rem == n0 + n1 or rem == n0 * n1;
    }
    const a: u32 = nums[idx];
    if (a == 0) {
        if (rem == 0) return true;
        return canMake1U32(nums, idx - 1, rem);
    }
    if (rem < a) return false;
    if (rem % a == 0 and canMake1U32(nums, idx - 1, rem / a)) return true;
    return canMake1U32(nums, idx - 1, rem - a);
}

fn canMake1(nums: []const u16, idx: usize, rem: u64) bool {
    if (rem <= std.math.maxInt(u32)) {
        return canMake1U32(nums, idx, @intCast(rem));
    }
    if (idx == 0) return false;
    if (idx == 1) {
        const n0: u64 = nums[0];
        const n1: u64 = nums[1];
        return rem == n0 + n1 or rem == n0 * n1;
    }
    const a: u64 = nums[idx];
    if (a == 0) return canMake1(nums, idx - 1, rem);
    if (rem % a == 0 and canMake1(nums, idx - 1, rem / a)) return true;
    return canMake1(nums, idx - 1, rem - a);
}

inline fn pow10Of(v: u16) u32 {
    if (v < 10) return 10;
    if (v < 100) return 100;
    if (v < 1000) return 1000;
    if (v < 10000) return 10000;
    return 100000;
}

fn canMake2U32(nums: []const u16, idx: usize, rem: u32) bool {
    if (idx == 0) return rem == nums[0];
    if (idx == 1) {
        const n0: u64 = nums[0];
        const n1: u16 = nums[1];
        const p: u64 = pow10Of(n1);
        return rem == n0 + n1 or rem == n0 * n1 or rem == n0 * p + n1;
    }
    const a: u32 = nums[idx];
    if (a == 0) {
        if (rem == 0) return true;
        if (rem % 10 == 0 and canMake2U32(nums, idx - 1, rem / 10)) return true;
        return canMake2U32(nums, idx - 1, rem);
    }
    if (rem < a) return false;
    if (a < 10) {
        if (rem % 10 == a and canMake2U32(nums, idx - 1, rem / 10)) return true;
    } else if (a < 100) {
        if (rem % 100 == a and canMake2U32(nums, idx - 1, rem / 100)) return true;
    } else if (a < 1000) {
        if (rem % 1000 == a and canMake2U32(nums, idx - 1, rem / 1000)) return true;
    } else {
        const p = pow10Of(@intCast(a));
        if (rem % p == a and canMake2U32(nums, idx - 1, rem / p)) return true;
    }
    if (rem % a == 0 and canMake2U32(nums, idx - 1, rem / a)) return true;
    return canMake2U32(nums, idx - 1, rem - a);
}

fn canMake2(nums: []const u16, idx: usize, rem: u64) bool {
    if (rem <= std.math.maxInt(u32)) {
        return canMake2U32(nums, idx, @intCast(rem));
    }
    if (idx == 0) return false;
    if (idx == 1) {
        const n0: u64 = nums[0];
        const n1: u16 = nums[1];
        const p: u64 = pow10Of(n1);
        return rem == n0 + n1 or rem == n0 * n1 or rem == n0 * p + n1;
    }
    const a: u64 = nums[idx];
    if (a == 0) {
        if (rem % 10 == 0 and canMake2(nums, idx - 1, rem / 10)) return true;
        return canMake2(nums, idx - 1, rem);
    }
    if (a < 10) {
        if (rem % 10 == a and canMake2(nums, idx - 1, rem / 10)) return true;
    } else if (a < 100) {
        if (rem % 100 == a and canMake2(nums, idx - 1, rem / 100)) return true;
    } else if (a < 1000) {
        if (rem % 1000 == a and canMake2(nums, idx - 1, rem / 1000)) return true;
    } else {
        const p: u64 = pow10Of(@intCast(a));
        if (rem % p == a and canMake2(nums, idx - 1, rem / p)) return true;
    }
    if (rem % a == 0 and canMake2(nums, idx - 1, rem / a)) return true;
    return canMake2(nums, idx - 1, rem - a);
}

pub fn solve1(input: T) u64 {
    var total: u64 = 0;
    for (input.eqs) |eq| {
        const slice = input.nums[eq.start .. eq.start + eq.len];
        if (canMake1(slice, eq.len - 1, eq.target)) {
            total += eq.target;
        }
    }
    return total;
}

pub fn solve2(input: T) u64 {
    var total: u64 = 0;
    for (input.eqs) |eq| {
        const slice = input.nums[eq.start .. eq.start + eq.len];
        if (canMake2(slice, eq.len - 1, eq.target)) {
            total += eq.target;
        }
    }
    return total;
}

test "example" {
    const input =
        \\190: 10 19
        \\3267: 81 40 27
        \\83: 17 5
        \\156: 15 6
        \\7290: 6 8 6 15
        \\161011: 16 10 13
        \\192: 17 8 14
        \\21037: 9 7 18 13
        \\292: 11 6 16 20
    ;
    const parsed = try parse(input);
    try std.testing.expectEqual(@as(u64, 3749), solve1(parsed));
    try std.testing.expectEqual(@as(u64, 11387), solve2(parsed));
}
