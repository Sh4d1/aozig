const std = @import("std");

pub var alloc: std.mem.Allocator = std.heap.page_allocator;

const T = []const u8;

const tri = [10]u64{ 0, 0, 1, 3, 6, 10, 15, 21, 28, 36 };

pub fn parse(input: []const u8) !T {
    var end = input.len;
    while (end > 0 and (input[end - 1] == '\n' or input[end - 1] == '\r' or input[end - 1] == ' ')) {
        end -= 1;
    }
    return input[0..end];
}

pub fn solve1(digits: T) u64 {
    if (digits.len == 0) return 0;

    var l: usize = 0;
    var r: usize = (digits.len - 1) & ~@as(usize, 1);
    var pos: u64 = 0;
    var r_rem: u64 = digits[r] - '0';
    var checksum: u64 = 0;

    while (l < r) {
        const flen: u64 = digits[l] - '0';
        checksum += (l >> 1) * (flen * pos + tri[flen]);
        pos += flen;

        const l_gap = l + 1;
        var gap: u64 = digits[l_gap] - '0';
        while (gap > r_rem) {
            if (r_rem > 0) {
                checksum += (r >> 1) * (r_rem * pos + tri[r_rem]);
                pos += r_rem;
                gap -= r_rem;
            }
            if (r <= l_gap + 1) {
                r_rem = 0;
                gap = 0;
                break;
            }
            r -= 2;
            r_rem = digits[r] - '0';
        }
        if (gap > 0) {
            checksum += (r >> 1) * (gap * pos + tri[gap]);
            pos += gap;
            r_rem -= gap;
        }
        l += 2;
    }

    if (l == r and r_rem > 0) {
        checksum += (r >> 1) * (r_rem * pos + tri[r_rem]);
    }

    return checksum;
}

fn solve2Fallback(digits: T) !u64 {
    const n_files = (digits.len + 1) / 2;
    const num_gaps = digits.len / 2;
    const file_pos = try alloc.alloc(u32, n_files);
    const file_len = try alloc.alloc(u8, n_files);
    const gap_pos = try alloc.alloc(u32, num_gaps);

    const base = std.math.ceilPowerOfTwo(usize, @max(num_gaps, 1)) catch unreachable;
    const log_base: usize = @ctz(base);
    const tree = try alloc.alloc(u8, 2 * base);
    @memset(tree[base + num_gaps .. 2 * base], 0);

    var pos: u32 = 0;
    var i: usize = 0;
    var fid: usize = 0;
    while (i < digits.len) {
        const flen: u8 = digits[i] - '0';
        file_pos[fid] = pos;
        file_len[fid] = flen;
        pos += flen;
        i += 1;
        if (i < digits.len) {
            const glen: u8 = digits[i] - '0';
            gap_pos[fid] = pos;
            tree[base + fid] = glen;
            pos += glen;
            i += 1;
        }
        fid += 1;
    }

    var idx: usize = base;
    while (idx > 1) {
        idx -= 1;
        tree[idx] = @max(tree[idx * 2], tree[idx * 2 + 1]);
    }

    var checksum: u64 = 0;
    var min_impossible: u8 = 10;
    var id: usize = n_files;
    while (id > 0) {
        id -= 1;
        const s = file_len[id];
        if (s == 0) continue;
        var final_pos: u64 = file_pos[id];

        if (s < min_impossible and tree[1] >= s) {
            var v: usize = 1;
            for (0..log_base) |_| {
                const left = v << 1;
                v = left + @intFromBool(tree[left] < s);
            }
            const k = v - base;
            if (k >= id) {
                min_impossible = s;
            } else {
                final_pos = gap_pos[k];
                gap_pos[k] += s;
                tree[v] -= s;
                var cur = v;
                while (cur > 1) {
                    const p = cur >> 1;
                    const nm = @max(tree[cur], tree[cur ^ 1]);
                    if (tree[p] == nm) break;
                    tree[p] = nm;
                    cur = p;
                }
            }
        } else if (s < min_impossible) {
            min_impossible = s;
        }

        const su: u64 = s;
        checksum += @as(u64, id) * (su * final_pos + tri[su]);
    }

    return checksum;
}

pub fn solve2(digits: T) !u64 {
    if (digits.len == 0) return 0;
    const num_gaps = digits.len / 2;
    if (num_gaps == 0) return 0;
    if (num_gaps > 32768) return solve2Fallback(digits);

    const n_files = (digits.len + 1) / 2;
    const file_pos = try alloc.alloc(u32, n_files);
    const file_len = try alloc.alloc(u8, n_files);
    const gap_pos = try alloc.alloc(u32, num_gaps);

    const n_blocks = (num_gaps + 31) / 32;
    const l1_blocks = (n_blocks + 31) / 32;
    const leaves = try alloc.alloc(u8, n_blocks * 32);
    const l1 = try alloc.alloc(u8, l1_blocks * 32);
    @memset(leaves[num_gaps..], 0);
    @memset(l1[n_blocks..], 0);
    var root: [32]u8 = @splat(0);

    var pos: u32 = 0;
    var i: usize = 0;
    var fid: usize = 0;
    while (i + 1 < digits.len) : (i += 2) {
        const flen: u8 = digits[i] - '0';
        const glen: u8 = digits[i + 1] - '0';
        file_pos[fid] = pos;
        file_len[fid] = flen;
        pos += flen;
        gap_pos[fid] = pos;
        leaves[fid] = glen;
        pos += glen;
        fid += 1;
    }
    if (i < digits.len) {
        const flen: u8 = digits[i] - '0';
        file_pos[fid] = pos;
        file_len[fid] = flen;
    }

    for (0..n_blocks) |b| {
        const v: @Vector(32, u8) = leaves[b * 32 ..][0..32].*;
        l1[b] = @reduce(.Max, v);
    }
    for (0..l1_blocks) |b| {
        const v: @Vector(32, u8) = l1[b * 32 ..][0..32].*;
        root[b] = @reduce(.Max, v);
    }

    var checksum: u64 = 0;
    var min_impossible: u8 = 10;
    var id: usize = n_files;
    while (id > 1) {
        id -= 1;
        const s = file_len[id];
        if (s == 0) continue;
        var final_pos: u64 = file_pos[id];

        if (s < min_impossible) {
            const s_vec: @Vector(32, u8) = @splat(s);
            const r_vec: @Vector(32, u8) = root;
            const r_mask: u32 = @bitCast(r_vec >= s_vec);
            if (r_mask == 0) {
                min_impossible = s;
            } else {
                const idx0: usize = @ctz(r_mask);
                if (idx0 * 1024 >= id) {
                    min_impossible = s;
                } else {
                    const l1_vec: @Vector(32, u8) = l1[idx0 * 32 ..][0..32].*;
                    const l1_mask: u32 = @bitCast(l1_vec >= s_vec);
                    const idx1: usize = @ctz(l1_mask);
                    const b = idx0 * 32 + idx1;
                    if (b * 32 >= id) {
                        min_impossible = s;
                    } else {
                        const lf_vec: @Vector(32, u8) = leaves[b * 32 ..][0..32].*;
                        const lf_mask: u32 = @bitCast(lf_vec >= s_vec);
                        const idx2: usize = @ctz(lf_mask);
                        const k = b * 32 + idx2;
                        if (k >= id) {
                            min_impossible = s;
                        } else {
                            final_pos = gap_pos[k];
                            gap_pos[k] += s;
                            leaves[k] -= s;
                            const new_l1 = @reduce(.Max, @as(@Vector(32, u8), leaves[b * 32 ..][0..32].*));
                            if (new_l1 != l1[b]) {
                                l1[b] = new_l1;
                                root[idx0] = @reduce(.Max, @as(@Vector(32, u8), l1[idx0 * 32 ..][0..32].*));
                            }
                        }
                    }
                }
            }
        }

        const su: u64 = s;
        checksum += @as(u64, id) * (su * final_pos + tri[su]);
    }

    return checksum;
}

test "example" {
    const input = "2333133121414131402\n";
    const parsed = try parse(input);
    try std.testing.expectEqual(@as(u64, 1928), solve1(parsed));
    try std.testing.expectEqual(@as(u64, 2858), try solve2(parsed));
}
