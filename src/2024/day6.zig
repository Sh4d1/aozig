const std = @import("std");
const aozig = @import("aozig");

pub var alloc: std.mem.Allocator = std.heap.page_allocator;

const Input = struct {
    w: usize,
    h: usize,
    start_r: usize,
    start_c: usize,
    walls: []u8,
    row_mask: [][3]u64,
    col_mask: [][3]u64,
    use_fast: bool,
};

const T = Input;

pub fn parse(input: []const u8) !T {
    const nl = std.mem.indexOfScalar(u8, input, '\n') orelse input.len;
    const w = if (nl > 0 and input[nl - 1] == '\r') nl - 1 else nl;
    if (w == 0) return error.InvalidInput;

    const stride = if (nl < input.len) nl + 1 else input.len;
    var actual_h = if (stride > 0) (input.len + stride - 1) / stride else 0;
    while (actual_h > 0) {
        const off = (actual_h - 1) * stride;
        if (off >= input.len or input[off] == '\n' or input[off] == '\r') {
            actual_h -= 1;
        } else break;
    }

    if (w <= 192 and actual_h <= 192 and actual_h > 0) {
        // Verify uniform stride on last line
        const last_end = (actual_h - 1) * stride + w;
        if (last_end <= input.len) {
            const walls = try alloc.alloc(u8, actual_h * w);
            const row_mask = try alloc.alloc([3]u64, actual_h);
            const col_mask = try alloc.alloc([3]u64, w);
            @memset(col_mask, .{ 0, 0, 0 });

            var start_r: usize = 0;
            var start_c: usize = 0;

            const hash_vec: @Vector(32, u8) = @splat('#');
            const caret_vec: @Vector(32, u8) = @splat('^');
            const one_vec: @Vector(32, u8) = @splat(1);
            const zero_vec: @Vector(32, u8) = @splat(0);

            for (0..actual_h) |r| {
                const row = input[r * stride .. r * stride + w];
                const wrow = walls[r * w .. r * w + w];
                var c: usize = 0;
                var rm = [3]u64{ 0, 0, 0 };
                while (c + 32 <= w) : (c += 32) {
                    const chunk: @Vector(32, u8) = row[c..][0..32].*;
                    const is_hash = chunk == hash_vec;
                    wrow[c..][0..32].* = @select(u8, is_hash, one_vec, zero_vec);
                    const hmask: u32 = @bitCast(is_hash);
                    if (hmask != 0) {
                        rm[c >> 6] |= @as(u64, hmask) << @intCast(c & 63);
                    }
                    const cmask: u32 = @bitCast(chunk == caret_vec);
                    if (cmask != 0) {
                        start_r = r;
                        start_c = c + @ctz(cmask);
                    }
                }
                while (c < w) : (c += 1) {
                    const ch = row[c];
                    if (ch == '#') {
                        wrow[c] = 1;
                        rm[c >> 6] |= @as(u64, 1) << @intCast(c & 63);
                    } else {
                        wrow[c] = 0;
                        if (ch == '^') {
                            start_r = r;
                            start_c = c;
                        }
                    }
                }
                row_mask[r] = rm;

                const r_word = r >> 6;
                const r_bit = @as(u64, 1) << @intCast(r & 63);
                for (0..3) |wi| {
                    var bits = rm[wi];
                    while (bits != 0) {
                        const b = @ctz(bits);
                        col_mask[wi * 64 + b][r_word] |= r_bit;
                        bits &= bits - 1;
                    }
                }
            }

            return .{
                .w = w,
                .h = actual_h,
                .start_r = start_r,
                .start_c = start_c,
                .walls = walls,
                .row_mask = row_mask,
                .col_mask = col_mask,
                .use_fast = true,
            };
        }
    }

    var walls_list: std.ArrayList(u8) = try .initCapacity(alloc, input.len);
    var start_r: usize = 0;
    var start_c: usize = 0;
    var r: usize = 0;
    var c: usize = 0;

    for (input) |ch| {
        if (ch == '\r') continue;
        if (ch == '\n') {
            if (c > 0) {
                if (c != w) return error.InvalidInput;
                r += 1;
                c = 0;
            }
            continue;
        }
        if (ch == '#') {
            walls_list.appendAssumeCapacity(1);
        } else {
            if (ch == '^') {
                start_r = r;
                start_c = c;
            }
            walls_list.appendAssumeCapacity(0);
        }
        c += 1;
    }
    if (c > 0) {
        if (c != w) return error.InvalidInput;
        r += 1;
    }

    return .{
        .w = w,
        .h = r,
        .start_r = start_r,
        .start_c = start_c,
        .walls = try walls_list.toOwnedSlice(alloc),
        .row_mask = &.{},
        .col_mask = &.{},
        .use_fast = false,
    };
}

inline fn prevWall(m: *const [3]u64, pos: u8) ?u8 {
    const idx = pos >> 6;
    const bit: u6 = @intCast(pos & 63);
    const low_mask = (@as(u64, 1) << bit) - 1;
    if (idx == 0) {
        const w0 = m[0] & low_mask;
        if (w0 != 0) return @intCast(63 - @as(u8, @clz(w0)));
        return null;
    } else if (idx == 1) {
        const w1 = m[1] & low_mask;
        if (w1 != 0) return @intCast(127 - @as(u8, @clz(w1)));
        const w0 = m[0];
        if (w0 != 0) return @intCast(63 - @as(u8, @clz(w0)));
        return null;
    } else {
        const w2 = m[2] & low_mask;
        if (w2 != 0) return @intCast(191 - @as(u8, @clz(w2)));
        const w1 = m[1];
        if (w1 != 0) return @intCast(127 - @as(u8, @clz(w1)));
        const w0 = m[0];
        if (w0 != 0) return @intCast(63 - @as(u8, @clz(w0)));
        return null;
    }
}

inline fn nextWall(m: *const [3]u64, pos: u8) ?u8 {
    const idx = pos >> 6;
    const bit: u6 = @intCast(pos & 63);
    const hi_mask = @as(u64, 0xFFFFFFFFFFFFFFFE) << bit;
    if (idx == 0) {
        const w0 = m[0] & hi_mask;
        if (w0 != 0) return @intCast(@ctz(w0));
        const w1 = m[1];
        if (w1 != 0) return @intCast(64 + @as(u8, @ctz(w1)));
        const w2 = m[2];
        if (w2 != 0) return @intCast(128 + @as(u8, @ctz(w2)));
        return null;
    } else if (idx == 1) {
        const w1 = m[1] & hi_mask;
        if (w1 != 0) return @intCast(64 + @as(u8, @ctz(w1)));
        const w2 = m[2];
        if (w2 != 0) return @intCast(128 + @as(u8, @ctz(w2)));
        return null;
    } else {
        const w2 = m[2] & hi_mask;
        if (w2 != 0) return @intCast(128 + @as(u8, @ctz(w2)));
        return null;
    }
}

pub fn solve1(input: T) !usize {
    if (input.use_fast) {
        var vis: [192][3]u64 = @splat(.{ 0, 0, 0 });
        var r: u8 = @intCast(input.start_r);
        var c: u8 = @intCast(input.start_c);
        var dir: u2 = 0;

        while (true) {
            switch (dir) {
                0 => {
                    const wr = prevWall(&input.col_mask[c], r);
                    const nr: u8 = if (wr) |w_r| w_r + 1 else 0;
                    const cw = c >> 6;
                    const cb = @as(u64, 1) << @intCast(c & 63);
                    var rr: usize = nr;
                    while (rr <= r) : (rr += 1) {
                        vis[rr][cw] |= cb;
                    }
                    if (wr == null) break;
                    r = nr;
                    dir = 1;
                },
                1 => {
                    const wc = nextWall(&input.row_mask[r], c);
                    const nc: u8 = if (wc) |w_c| w_c - 1 else @intCast(input.w - 1);
                    var cc: usize = c;
                    while (cc <= nc) : (cc += 1) {
                        vis[r][cc >> 6] |= @as(u64, 1) << @intCast(cc & 63);
                    }
                    if (wc == null) break;
                    c = nc;
                    dir = 2;
                },
                2 => {
                    const wr = nextWall(&input.col_mask[c], r);
                    const nr: u8 = if (wr) |w_r| w_r - 1 else @intCast(input.h - 1);
                    const cw = c >> 6;
                    const cb = @as(u64, 1) << @intCast(c & 63);
                    var rr: usize = r;
                    while (rr <= nr) : (rr += 1) {
                        vis[rr][cw] |= cb;
                    }
                    if (wr == null) break;
                    r = nr;
                    dir = 3;
                },
                3 => {
                    const wc = prevWall(&input.row_mask[r], c);
                    const nc: u8 = if (wc) |w_c| w_c + 1 else 0;
                    var cc: usize = nc;
                    while (cc <= c) : (cc += 1) {
                        vis[r][cc >> 6] |= @as(u64, 1) << @intCast(cc & 63);
                    }
                    if (wc == null) break;
                    c = nc;
                    dir = 0;
                },
            }
        }

        var total: usize = 0;
        for (0..input.h) |row| {
            total += @popCount(vis[row][0]) + @popCount(vis[row][1]) + @popCount(vis[row][2]);
        }
        return total;
    }

    const w = input.w;
    const h = input.h;
    const walls = input.walls;
    const visited = try alloc.alloc(u8, w * h);
    @memset(visited, 0);

    var r = input.start_r;
    var c = input.start_c;
    var dir: u2 = 0;
    visited[r * w + c] = 1;
    var count: usize = 1;

    while (true) {
        var nr = r;
        var nc = c;
        switch (dir) {
            0 => {
                if (r == 0) break;
                nr = r - 1;
            },
            1 => {
                if (c + 1 == w) break;
                nc = c + 1;
            },
            2 => {
                if (r + 1 == h) break;
                nr = r + 1;
            },
            3 => {
                if (c == 0) break;
                nc = c - 1;
            },
        }
        const npos = nr * w + nc;
        if (walls[npos] != 0) {
            dir +%= 1;
        } else {
            if (visited[npos] == 0) {
                visited[npos] = 1;
                count += 1;
            }
            r = nr;
            c = nc;
        }
    }
    return count;
}

const TpCycle = extern struct {
    r0: u8,
    c1: u8,
    r2: u8,
    c3: u8,
    next_tp: u16,
    pad: u16 = 0,
};

const ExitMask = struct {
    rm: [3]u64,
    cm: [3]u64,
};

inline fn stepDir0(h: usize, jump0: []const u8, r: u8, c: u8, or_r: u8, oc_c: u8) ?u8 {
    const jr = jump0[@as(usize, c) * h + r];
    if (c == oc_c and or_r < r and (jr == 255 or or_r >= jr)) return or_r + 1;
    if (jr == 255) return null;
    return jr;
}
inline fn stepDir1(w: usize, jump1: []const u8, r: u8, c: u8, or_r: u8, oc_c: u8) ?u8 {
    const jc = jump1[@as(usize, r) * w + c];
    if (r == or_r and oc_c > c and (jc == 255 or oc_c <= jc)) return oc_c - 1;
    if (jc == 255) return null;
    return jc;
}
inline fn stepDir2(h: usize, jump2: []const u8, r: u8, c: u8, or_r: u8, oc_c: u8) ?u8 {
    const jr = jump2[@as(usize, c) * h + r];
    if (c == oc_c and or_r > r and (jr == 255 or or_r <= jr)) return or_r - 1;
    if (jr == 255) return null;
    return jr;
}

inline fn isLoopTp(
    w: usize,
    h: usize,
    jump0: []const u8,
    jump1: []const u8,
    jump2: []const u8,
    jump3: []const u8,
    jump3_tp: []const u16,
    tp_r: *const [1024]u8,
    tp_c: *const [1024]u8,
    tp_cycles: *const [1024]TpCycle,
    tp_masks: *const [1024]ExitMask,
    tp_preloop: *const [1024]bool,
    seen_tp: *[1024]u16,
    gen: u16,
    start_r: u8,
    start_c: u8,
    start_dir: u2,
    or_r: u8,
    oc_c: u8,
) bool {
    var r = start_r;
    var c = start_c;
    var hit_obs_w = false;
    var cur_tp: u16 = 0xFFFF;

    if (start_dir == 0) {
        hit_obs_w = true;
        r = stepDir0(h, jump0, r, c, or_r, oc_c) orelse return false;
        c = stepDir1(w, jump1, r, c, or_r, oc_c) orelse return false;
        r = stepDir2(h, jump2, r, c, or_r, oc_c) orelse return false;
        const pos3 = @as(usize, r) * w + c;
        const jc3 = jump3[pos3];
        if (r == or_r and oc_c < c and (jc3 == 255 or oc_c >= jc3)) {
            return true;
        } else if (jc3 == 255) {
            return false;
        } else {
            cur_tp = jump3_tp[pos3];
        }
    } else {
        if (start_dir == 1) {
            c = stepDir1(w, jump1, r, c, or_r, oc_c) orelse return false;
            r = stepDir2(h, jump2, r, c, or_r, oc_c) orelse return false;
        } else if (start_dir == 2) {
            r = stepDir2(h, jump2, r, c, or_r, oc_c) orelse return false;
        }
        const pos3 = @as(usize, r) * w + c;
        const jc3 = jump3[pos3];
        if (r == or_r and oc_c < c and (jc3 == 255 or oc_c >= jc3)) {
            hit_obs_w = true;
            c = oc_c + 1;
            while (true) {
                r = stepDir0(h, jump0, r, c, or_r, oc_c) orelse return false;
                c = stepDir1(w, jump1, r, c, or_r, oc_c) orelse return false;
                r = stepDir2(h, jump2, r, c, or_r, oc_c) orelse return false;
                const p3 = @as(usize, r) * w + c;
                const j3 = jump3[p3];
                if (r == or_r and oc_c < c and (j3 == 255 or oc_c >= j3)) {
                    return true;
                } else if (j3 == 255) {
                    return false;
                } else {
                    cur_tp = jump3_tp[p3];
                    break;
                }
            }
        } else if (jc3 == 255) {
            return false;
        } else {
            cur_tp = jump3_tp[pos3];
        }
    }

    const or_w = or_r >> 6;
    const or_b: u6 = @intCast(or_r & 63);
    const oc_w = oc_c >> 6;
    const oc_b: u6 = @intCast(oc_c & 63);

    const m = &tp_masks[cur_tp];
    if ((((m.rm[or_w] >> or_b) | (m.cm[oc_w] >> oc_b)) & 1) == 0) {
        return tp_preloop[cur_tp];
    }

    while (true) {
        if (seen_tp[cur_tp] == gen) return true;
        seen_tp[cur_tp] = gen;

        const cyc = tp_cycles[cur_tp];
        c = tp_c[cur_tp];
        const hit = @intFromBool(c == oc_c) | @intFromBool(cyc.r0 == or_r) | @intFromBool(cyc.c1 == oc_c) | @intFromBool(cyc.r2 == or_r);
        if (hit == 0) {
            if (cyc.next_tp == 0xFFFF) return false;
            cur_tp = cyc.next_tp;
        } else {
            r = tp_r[cur_tp];
            while (true) {
                r = stepDir0(h, jump0, r, c, or_r, oc_c) orelse return false;
                c = stepDir1(w, jump1, r, c, or_r, oc_c) orelse return false;
                r = stepDir2(h, jump2, r, c, or_r, oc_c) orelse return false;
                const p3 = @as(usize, r) * w + c;
                const j3 = jump3[p3];
                if (r == or_r and oc_c < c and (j3 == 255 or oc_c >= j3)) {
                    if (hit_obs_w) return true;
                    hit_obs_w = true;
                    c = oc_c + 1;
                } else if (j3 == 255) {
                    return false;
                } else {
                    cur_tp = jump3_tp[p3];
                    break;
                }
            }
        }
    }
}

inline fn isLoopFallback(
    w: usize,
    jump0: []const u16,
    jump1: []const u16,
    jump2: []const u16,
    jump3: []const u16,
    seen: []u16,
    gen: u16,
    start_r: usize,
    start_c: usize,
    start_dir: u2,
    or_r: usize,
    oc_c: usize,
) bool {
    var r = start_r;
    var c = start_c;
    var dir = start_dir;

    while (true) {
        const pos = r * w + c;
        switch (dir) {
            0 => {
                if (seen[pos] == gen) return true;
                seen[pos] = gen;
                const jr = jump0[pos];
                if (c == oc_c and or_r < r and (jr == 0xFFFF or or_r >= jr)) {
                    r = or_r + 1;
                } else if (jr == 0xFFFF) {
                    return false;
                } else {
                    r = jr;
                }
                dir = 1;
            },
            1 => {
                const jc = jump1[pos];
                if (r == or_r and oc_c > c and (jc == 0xFFFF or oc_c <= jc)) {
                    c = oc_c - 1;
                } else if (jc == 0xFFFF) {
                    return false;
                } else {
                    c = jc;
                }
                dir = 2;
            },
            2 => {
                const jr = jump2[pos];
                if (c == oc_c and or_r > r and (jr == 0xFFFF or or_r <= jr)) {
                    r = or_r - 1;
                } else if (jr == 0xFFFF) {
                    return false;
                } else {
                    r = jr;
                }
                dir = 3;
            },
            3 => {
                const jc = jump3[pos];
                if (r == or_r and oc_c < c and (jc == 0xFFFF or oc_c >= jc)) {
                    c = oc_c + 1;
                } else if (jc == 0xFFFF) {
                    return false;
                } else {
                    c = jc;
                }
                dir = 0;
            },
        }
    }
}

fn solve2Fallback(input: T) !usize {
    const w = input.w;
    const h = input.h;
    const n = w * h;
    const walls = input.walls;

    const jump_buf = try alloc.alloc(u16, 4 * n);
    const jump0 = jump_buf[0..n];
    const jump1 = jump_buf[n .. 2 * n];
    const jump2 = jump_buf[2 * n .. 3 * n];
    const jump3 = jump_buf[3 * n .. 4 * n];
    const last_col = try alloc.alloc(u16, w);

    @memset(last_col, 0xFFFF);
    for (0..h) |row| {
        const row_off = row * w;
        for (0..w) |col| {
            if (walls[row_off + col] != 0) {
                last_col[col] = @intCast(row + 1);
            } else {
                jump0[row_off + col] = last_col[col];
            }
        }
    }

    @memset(last_col, 0xFFFF);
    var row_rev: usize = h;
    while (row_rev > 0) {
        row_rev -= 1;
        const row_off = row_rev * w;
        for (0..w) |col| {
            if (walls[row_off + col] != 0) {
                if (row_rev > 0) last_col[col] = @intCast(row_rev - 1);
            } else {
                jump2[row_off + col] = last_col[col];
            }
        }
    }

    for (0..h) |row| {
        const row_off = row * w;
        var last_left: u16 = 0xFFFF;
        for (0..w) |col| {
            if (walls[row_off + col] != 0) {
                last_left = @intCast(col + 1);
            } else {
                jump3[row_off + col] = last_left;
            }
        }
        var last_right: u16 = 0xFFFF;
        var col_rev: usize = w;
        while (col_rev > 0) {
            col_rev -= 1;
            if (walls[row_off + col_rev] != 0) {
                if (col_rev > 0) last_right = @intCast(col_rev - 1);
            } else {
                jump1[row_off + col_rev] = last_right;
            }
        }
    }

    const visited = try alloc.alloc(u8, n);
    @memset(visited, 0);
    const seen = try alloc.alloc(u16, n);
    @memset(seen, 0);

    var r = input.start_r;
    var c = input.start_c;
    var dir: u2 = 0;
    visited[r * w + c] = 1;
    var gen: u16 = 0;
    var loops: usize = 0;

    while (true) {
        var nr = r;
        var nc = c;
        switch (dir) {
            0 => {
                if (r == 0) break;
                nr = r - 1;
            },
            1 => {
                if (c + 1 == w) break;
                nc = c + 1;
            },
            2 => {
                if (r + 1 == h) break;
                nr = r + 1;
            },
            3 => {
                if (c == 0) break;
                nc = c - 1;
            },
        }
        const npos = nr * w + nc;
        if (walls[npos] != 0) {
            dir +%= 1;
        } else {
            if (visited[npos] == 0) {
                visited[npos] = 1;
                gen +%= 1;
                if (gen == 0) {
                    @memset(seen, 0);
                    gen = 1;
                }
                if (isLoopFallback(w, jump0, jump1, jump2, jump3, seen, gen, r, c, dir +% 1, nr, nc)) {
                    loops += 1;
                }
            }
            r = nr;
            c = nc;
        }
    }
    return loops;
}

const Candidate = extern struct {
    sr: u8,
    sc: u8,
    sdir: u8,
    pad: u8 = 0,
};

const PaddedCount = struct {
    val: usize align(64) = 0,
};

const JumpBuildCtx = struct {
    w: usize,
    h: usize,
    walls: [*]const u8,
    col_mask: [*]const [3]u64,
    row_mask: [*]const [3]u64,
    row_tp_base: [*]const u16,
    jump0: [*]u8,
    jump1: [*]u8,
    jump2: [*]u8,
    jump3: [*]u8,
    jump3_tp: [*]u16,
    tp_r: [*]u8,
    tp_c: [*]u8,
};

fn buildJumpsWorker(ctx: JumpBuildCtx, tid: usize, n_workers: usize) void {
    const w = ctx.w;
    const h = ctx.h;

    const col_start = (w * tid) / n_workers;
    const col_end = (w * (tid + 1)) / n_workers;
    for (col_start..col_end) |col| {
        const col_off = col * h;
        const cm = ctx.col_mask[col];
        var prev_r: usize = 0;
        var last_up: u8 = 255;
        inline for (0..3) |wi| {
            var bits = cm[wi];
            while (bits != 0) {
                const b = @ctz(bits);
                const row = wi * 64 + b;
                if (row > prev_r) {
                    @memset(ctx.jump0[col_off + prev_r .. col_off + row], last_up);
                    @memset(ctx.jump2[col_off + prev_r .. col_off + row], @intCast(row - 1));
                }
                last_up = @intCast(row + 1);
                prev_r = row + 1;
                bits &= bits - 1;
            }
        }
        if (prev_r < h) {
            @memset(ctx.jump0[col_off + prev_r .. col_off + h], last_up);
            @memset(ctx.jump2[col_off + prev_r .. col_off + h], 255);
        }
    }

    const row_start = (h * tid) / n_workers;
    const row_end = (h * (tid + 1)) / n_workers;
    for (row_start..row_end) |row| {
        const row_off = row * w;
        const rm = ctx.row_mask[row];
        var prev_c: usize = 0;
        var last_left: u8 = 255;
        var last_tp: u16 = 0xFFFF;
        var next_tp_id: u16 = ctx.row_tp_base[row];
        inline for (0..3) |wi| {
            var bits = rm[wi];
            while (bits != 0) {
                const b = @ctz(bits);
                const col = wi * 64 + b;
                if (col > prev_c) {
                    @memset(ctx.jump3[row_off + prev_c .. row_off + col], last_left);
                    @memset(ctx.jump3_tp[row_off + prev_c .. row_off + col], last_tp);
                    @memset(ctx.jump1[row_off + prev_c .. row_off + col], @intCast(col - 1));
                }
                if (col + 1 < w and ctx.walls[row_off + col + 1] == 0) {
                    const tp_id = next_tp_id;
                    next_tp_id += 1;
                    ctx.tp_r[tp_id] = @intCast(row);
                    ctx.tp_c[tp_id] = @intCast(col + 1);
                    last_tp = tp_id;
                    last_left = @intCast(col + 1);
                } else {
                    last_tp = 0xFFFF;
                    last_left = @intCast(col + 1);
                }
                prev_c = col + 1;
                bits &= bits - 1;
            }
        }
        if (prev_c < w) {
            @memset(ctx.jump3[row_off + prev_c .. row_off + w], last_left);
            @memset(ctx.jump3_tp[row_off + prev_c .. row_off + w], last_tp);
            @memset(ctx.jump1[row_off + prev_c .. row_off + w], 255);
        }
    }
}

const LoopCheckCtx = struct {
    w: usize,
    h: usize,
    nt: usize,
    jump0: []const u8,
    jump1: []const u8,
    jump2: []const u8,
    jump3: []const u8,
    jump3_tp: []const u16,
    tp_r: *const [1024]u8,
    tp_c: *const [1024]u8,
    tp_cycles: *const [1024]TpCycle,
    tp_masks: *const [1024]ExitMask,
    tp_preloop: *const [1024]bool,
    cands: []const Candidate,
    next_idx: *std.atomic.Value(usize),
    results: *[aozig.pool.max_workers]PaddedCount,
};

fn checkLoopsWorker(ctx: LoopCheckCtx, tid: usize, _: usize) void {
    var seen_tp: [1024]u16 = undefined;
    @memset(seen_tp[0..ctx.nt], 0);
    var gen: u16 = 0;
    var local_loops: usize = 0;

    const dr_tab = [4]i16{ 0, -1, 0, 1 };
    const dc_tab = [4]i16{ -1, 0, 1, 0 };
    const n_cands = ctx.cands.len;
    const chunk: usize = 32;

    while (true) {
        const start = ctx.next_idx.fetchAdd(chunk, .monotonic);
        if (start >= n_cands) break;
        const end = @min(start + chunk, n_cands);
        for (ctx.cands[start..end]) |cand| {
            gen +%= 1;
            if (gen == 0) {
                @memset(seen_tp[0..ctx.nt], 0);
                gen = 1;
            }
            const sdir: u2 = @intCast(cand.sdir);
            const or_r: u8 = @intCast(@as(i16, cand.sr) + dr_tab[sdir]);
            const oc_c: u8 = @intCast(@as(i16, cand.sc) + dc_tab[sdir]);
            if (isLoopTp(
                ctx.w,
                ctx.h,
                ctx.jump0,
                ctx.jump1,
                ctx.jump2,
                ctx.jump3,
                ctx.jump3_tp,
                ctx.tp_r,
                ctx.tp_c,
                ctx.tp_cycles,
                ctx.tp_masks,
                ctx.tp_preloop,
                &seen_tp,
                gen,
                cand.sr,
                cand.sc,
                sdir,
                or_r,
                oc_c,
            )) {
                local_loops += 1;
            }
        }
    }
    ctx.results[tid].val = local_loops;
}

pub fn solve2(input: T) !usize {
    if (!input.use_fast) return solve2Fallback(input);

    const w = input.w;
    const h = input.h;
    const n = w * h;
    const walls = input.walls;

    var tp_r_buf: [1024]u8 = undefined;
    var tp_c_buf: [1024]u8 = undefined;

    var row_tp_base: [192]u16 = undefined;
    var num_tps_total: usize = 0;
    const max_col = w - 1;
    var valid_mask: [3]u64 = .{ 0, 0, 0 };
    inline for (0..3) |wi| {
        const lo = wi * 64;
        if (max_col > lo) {
            if (max_col >= lo + 64) {
                valid_mask[wi] = ~@as(u64, 0);
            } else {
                valid_mask[wi] = (@as(u64, 1) << @intCast(max_col - lo)) - 1;
            }
        }
    }
    for (0..h) |row| {
        row_tp_base[row] = @intCast(num_tps_total);
        const rm = input.row_mask[row];
        const next0 = (rm[0] >> 1) | (rm[1] << 63);
        const next1 = (rm[1] >> 1) | (rm[2] << 63);
        const next2 = rm[2] >> 1;
        const tp0 = rm[0] & ~next0 & valid_mask[0];
        const tp1 = rm[1] & ~next1 & valid_mask[1];
        const tp2 = rm[2] & ~next2 & valid_mask[2];
        num_tps_total += @popCount(tp0) + @popCount(tp1) + @popCount(tp2);
    }
    if (num_tps_total > 1024) return solve2Fallback(input);
    const nt = num_tps_total;

    const jump_buf = try alloc.alloc(u8, 4 * n);
    const jump0 = jump_buf[0..n]; // col * h + row
    const jump1 = jump_buf[n .. 2 * n]; // row * w + col
    const jump2 = jump_buf[2 * n .. 3 * n]; // col * h + row
    const jump3 = jump_buf[3 * n .. 4 * n]; // row * w + col
    const jump3_tp = try alloc.alloc(u16, n);

    const jb_ctx = JumpBuildCtx{
        .w = w,
        .h = h,
        .walls = walls.ptr,
        .col_mask = input.col_mask.ptr,
        .row_mask = input.row_mask.ptr,
        .row_tp_base = &row_tp_base,
        .jump0 = jump0.ptr,
        .jump1 = jump1.ptr,
        .jump2 = jump2.ptr,
        .jump3 = jump3.ptr,
        .jump3_tp = jump3_tp.ptr,
        .tp_r = &tp_r_buf,
        .tp_c = &tp_c_buf,
    };

    if (w >= 32 and h >= 32) {
        aozig.pool.runLimited(6, jb_ctx, buildJumpsWorker);
    } else {
        buildJumpsWorker(jb_ctx, 0, 1);
    }

    var tp_cycles: [1024]TpCycle = undefined;
    var tp_masks: [1024]ExitMask = undefined;
    var tp_state: [1024]u8 = undefined;
    @memset(tp_state[0..nt], 0);
    var tp_preloop: [1024]bool = undefined;
    @memset(tp_preloop[0..nt], false);

    for (0..nt) |tid| {
        const r = tp_r_buf[tid];
        const c = tp_c_buf[tid];
        const r0 = jump0[@as(usize, c) * h + r];
        if (r0 == 255) {
            tp_cycles[tid] = .{ .r0 = 255, .c1 = 255, .r2 = 255, .c3 = 255, .next_tp = 0xFFFF };
            continue;
        }
        const c1 = jump1[@as(usize, r0) * w + c];
        if (c1 == 255) {
            tp_cycles[tid] = .{ .r0 = r0, .c1 = 255, .r2 = 255, .c3 = 255, .next_tp = 0xFFFF };
            continue;
        }
        const r2 = jump2[@as(usize, c1) * h + r0];
        if (r2 == 255) {
            tp_cycles[tid] = .{ .r0 = r0, .c1 = c1, .r2 = 255, .c3 = 255, .next_tp = 0xFFFF };
            continue;
        }
        const p2 = @as(usize, r2) * w + c1;
        const c3 = jump3[p2];
        const ntp = jump3_tp[p2];
        tp_cycles[tid] = .{ .r0 = r0, .c1 = c1, .r2 = r2, .c3 = c3, .next_tp = ntp };
    }

    var stack: [1024]u16 = undefined;
    for (0..nt) |start_tid| {
        if (tp_state[start_tid] == 2) continue;
        var sp: usize = 0;
        var cur: u16 = @intCast(start_tid);
        while (cur != 0xFFFF and tp_state[cur] == 0) {
            tp_state[cur] = 1;
            stack[sp] = cur;
            sp += 1;
            cur = tp_cycles[cur].next_tp;
        }
        var child_rm = [3]u64{ 0, 0, 0 };
        var child_cm = [3]u64{ 0, 0, 0 };
        var is_pl = false;
        if (cur != 0xFFFF) {
            if (tp_state[cur] == 1) {
                is_pl = true;
                var idx = sp;
                var cyc_rm = [3]u64{ 0, 0, 0 };
                var cyc_cm = [3]u64{ 0, 0, 0 };
                while (idx > 0) {
                    idx -= 1;
                    const u = stack[idx];
                    const cyc = tp_cycles[u];
                    const uc = tp_c_buf[u];
                    cyc_cm[uc >> 6] |= @as(u64, 1) << @intCast(uc & 63);
                    cyc_rm[cyc.r0 >> 6] |= @as(u64, 1) << @intCast(cyc.r0 & 63);
                    cyc_cm[cyc.c1 >> 6] |= @as(u64, 1) << @intCast(cyc.c1 & 63);
                    cyc_rm[cyc.r2 >> 6] |= @as(u64, 1) << @intCast(cyc.r2 & 63);
                    if (u == cur) break;
                }
                child_rm = cyc_rm;
                child_cm = cyc_cm;
            } else {
                child_rm = tp_masks[cur].rm;
                child_cm = tp_masks[cur].cm;
                is_pl = tp_preloop[cur];
            }
        }
        while (sp > 0) {
            sp -= 1;
            const u = stack[sp];
            const cyc = tp_cycles[u];
            const uc = tp_c_buf[u];
            child_cm[uc >> 6] |= @as(u64, 1) << @intCast(uc & 63);
            if (cyc.r0 != 255) {
                child_rm[cyc.r0 >> 6] |= @as(u64, 1) << @intCast(cyc.r0 & 63);
                if (cyc.c1 != 255) {
                    child_cm[cyc.c1 >> 6] |= @as(u64, 1) << @intCast(cyc.c1 & 63);
                    if (cyc.r2 != 255) {
                        child_rm[cyc.r2 >> 6] |= @as(u64, 1) << @intCast(cyc.r2 & 63);
                    }
                }
            }
            tp_masks[u] = .{ .rm = child_rm, .cm = child_cm };
            tp_preloop[u] = is_pl;
            tp_state[u] = 2;
        }
    }

    var vis: [192][3]u64 = @splat(.{ 0, 0, 0 });
    const cands_buf = try alloc.alloc(Candidate, n);
    var n_cands: usize = 0;

    var r: usize = input.start_r;
    var c: usize = input.start_c;
    var dir: u2 = 0;
    vis[r][c >> 6] |= @as(u64, 1) << @intCast(c & 63);

    while (true) {
        switch (dir) {
            0 => {
                const jr = jump0[c * h + r];
                const stop: usize = if (jr == 255) 0 else jr;
                const cw = c >> 6;
                const cb = @as(u64, 1) << @intCast(c & 63);
                var rr = r;
                while (rr > stop) : (rr -= 1) {
                    const nr = rr - 1;
                    if ((vis[nr][cw] & cb) == 0) {
                        vis[nr][cw] |= cb;
                        cands_buf[n_cands] = .{ .sr = @intCast(rr), .sc = @intCast(c), .sdir = 1 };
                        n_cands += 1;
                    }
                }
                if (jr == 255) break;
                r = jr;
                dir = 1;
            },
            1 => {
                const jc = jump1[r * w + c];
                const stop: usize = if (jc == 255) w - 1 else jc;
                var cc = c;
                while (cc < stop) : (cc += 1) {
                    const nc = cc + 1;
                    const cw = nc >> 6;
                    const cb = @as(u64, 1) << @intCast(nc & 63);
                    if ((vis[r][cw] & cb) == 0) {
                        vis[r][cw] |= cb;
                        cands_buf[n_cands] = .{ .sr = @intCast(r), .sc = @intCast(cc), .sdir = 2 };
                        n_cands += 1;
                    }
                }
                if (jc == 255) break;
                c = jc;
                dir = 2;
            },
            2 => {
                const jr = jump2[c * h + r];
                const stop: usize = if (jr == 255) h - 1 else jr;
                const cw = c >> 6;
                const cb = @as(u64, 1) << @intCast(c & 63);
                var rr = r;
                while (rr < stop) : (rr += 1) {
                    const nr = rr + 1;
                    if ((vis[nr][cw] & cb) == 0) {
                        vis[nr][cw] |= cb;
                        cands_buf[n_cands] = .{ .sr = @intCast(rr), .sc = @intCast(c), .sdir = 3 };
                        n_cands += 1;
                    }
                }
                if (jr == 255) break;
                r = jr;
                dir = 3;
            },
            3 => {
                const jc = jump3[r * w + c];
                const stop: usize = if (jc == 255) 0 else jc;
                var cc = c;
                while (cc > stop) : (cc -= 1) {
                    const nc = cc - 1;
                    const cw = nc >> 6;
                    const cb = @as(u64, 1) << @intCast(nc & 63);
                    if ((vis[r][cw] & cb) == 0) {
                        vis[r][cw] |= cb;
                        cands_buf[n_cands] = .{ .sr = @intCast(r), .sc = @intCast(cc), .sdir = 0 };
                        n_cands += 1;
                    }
                }
                if (jc == 255) break;
                c = jc;
                dir = 0;
            },
        }
    }

    const cands = cands_buf[0..n_cands];
    if (n_cands < 64 or w < 32) {
        var seen_tp: [1024]u16 = undefined;
        @memset(seen_tp[0..nt], 0);
        var gen: u16 = 0;
        var loops: usize = 0;
        const dr_tab = [4]i16{ 0, -1, 0, 1 };
        const dc_tab = [4]i16{ -1, 0, 1, 0 };
        for (cands) |cand| {
            gen +%= 1;
            if (gen == 0) {
                @memset(seen_tp[0..nt], 0);
                gen = 1;
            }
            const sdir: u2 = @intCast(cand.sdir);
            const or_r: u8 = @intCast(@as(i16, cand.sr) + dr_tab[sdir]);
            const oc_c: u8 = @intCast(@as(i16, cand.sc) + dc_tab[sdir]);
            if (isLoopTp(
                w,
                h,
                jump0,
                jump1,
                jump2,
                jump3,
                jump3_tp,
                &tp_r_buf,
                &tp_c_buf,
                &tp_cycles,
                &tp_masks,
                &tp_preloop,
                &seen_tp,
                gen,
                cand.sr,
                cand.sc,
                sdir,
                or_r,
                oc_c,
            )) {
                loops += 1;
            }
        }
        return loops;
    }

    var next_idx: std.atomic.Value(usize) = .init(0);
    var results: [aozig.pool.max_workers]PaddedCount = @splat(.{});
    const ctx = LoopCheckCtx{
        .w = w,
        .h = h,
        .nt = nt,
        .jump0 = jump0,
        .jump1 = jump1,
        .jump2 = jump2,
        .jump3 = jump3,
        .jump3_tp = jump3_tp,
        .tp_r = &tp_r_buf,
        .tp_c = &tp_c_buf,
        .tp_cycles = &tp_cycles,
        .tp_masks = &tp_masks,
        .tp_preloop = &tp_preloop,
        .cands = cands,
        .next_idx = &next_idx,
        .results = &results,
    };
    aozig.pool.runLimited(14, ctx, checkLoopsWorker);

    var loops: usize = 0;
    const nw = @min(@as(usize, 14), aozig.pool.workerCount());
    for (0..nw) |tid| {
        loops += results[tid].val;
    }
    return loops;
}

test "example" {
    const input =
        \\....#.....
        \\.........#
        \\..........
        \\..#.......
        \\.......#..
        \\..........
        \\.#..^.....
        \\........#.
        \\#.........
        \\......#...
    ;
    const parsed = try parse(input);
    try std.testing.expectEqual(@as(usize, 41), try solve1(parsed));
    try std.testing.expectEqual(@as(usize, 6), try solve2(parsed));
}
