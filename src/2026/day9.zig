const std = @import("std");
const aozig = @import("aozig");

pub var alloc: std.mem.Allocator = std.heap.page_allocator;

const Grid = struct {
    data: []const u8,
    width: usize,
    height: usize,
    stride: usize,
};

const T = Grid;

const N: u8 = 1 << 0;
const E: u8 = 1 << 1;
const S: u8 = 1 << 2;
const W: u8 = 1 << 3;

const FN: u8 = N << 4;
const FE: u8 = E << 4;
const FS: u8 = S << 4;
const FW: u8 = W << 4;

const WALL: u8 = 0xF0;

const STACK_CAP = 160 * 160;

// For Part 1 (branchless): returns finalized state if exactly 2 req or 2 forb and not yet finalized, else returns input state `s`.
const FINALIZE_OR_SELF: [256]u8 = blk: {
    var lut: [256]u8 = undefined;
    for (0..256) |s| {
        const sb: u8 = @intCast(s);
        const r: u4 = @truncate(s);
        const f: u4 = @truncate(s >> 4);
        if ((r & f) == 0 and (r | f) != 0xF) {
            if (@popCount(r) == 2) {
                lut[s] = @as(u8, r) | (@as(u8, ~r) << 4);
            } else if (@popCount(f) == 2) {
                lut[s] = @as(u8, ~f) | (@as(u8, f) << 4);
            } else {
                lut[s] = sb;
            }
        } else {
            lut[s] = sb;
        }
    }
    break :blk lut;
};

// For Part 2:
// 0 = not ready / already finalized / wall
// 1 = req_cnt == 2, forb_cnt < 2 (forbid remaining)
// 2 = forb_cnt == 2, req_cnt < 2 (require remaining)
// 3 = contradiction (overlap or >2 req or >2 forb on non-wall)
const READY_LUT: [256]u8 = blk: {
    var lut: [256]u8 = @splat(0);
    for (0..256) |s| {
        if (s == WALL) {
            lut[s] = 0;
            continue;
        }
        const r: u4 = @truncate(s);
        const f: u4 = @truncate(s >> 4);
        const rc = @popCount(r);
        const fc = @popCount(f);
        if ((r & f) != 0 or rc > 2 or fc > 2) {
            lut[s] = 3;
        } else if (rc == 2 and fc < 2) {
            lut[s] = 1;
        } else if (fc == 2 and rc < 2) {
            lut[s] = 2;
        } else {
            lut[s] = 0;
        }
    }
    break :blk lut;
};

// Base print weight for any state with popCount(req) == 2 and not WALL; 0 otherwise.
const WEIGHT_LUT: [256]u8 = blk: {
    var lut: [256]u8 = @splat(0);
    for (0..256) |s| {
        if (s == WALL) continue;
        const r: u8 = @truncate(s & 0xF);
        lut[s] = switch (r) {
            N | S => 2, // '|'
            W | E => 3, // '-'
            S | E => 5, // 'F'
            S | W => 7, // '7'
            N | E => 11, // 'L'
            N | W => 13, // 'J'
            else => 0,
        };
    }
    break :blk lut;
};

const CHAR_MASK_LUT: [256]u8 = blk: {
    var lut: [256]u8 = @splat(0);
    lut['|'] = N | S;
    lut['-'] = W | E;
    lut['F'] = S | E;
    lut['7'] = S | W;
    lut['L'] = N | E;
    lut['J'] = N | W;
    break :blk lut;
};

pub fn parse(input: []const u8) !T {
    const trimmed = std.mem.trimEnd(u8, input, "\r\n");
    const nl = std.mem.indexOfScalar(u8, trimmed, '\n') orelse trimmed.len;
    const width = if (nl > 0 and trimmed[nl - 1] == '\r') nl - 1 else nl;
    const stride = if (nl < trimmed.len) nl + 1 else width;
    const height = (trimmed.len + (stride - width)) / stride;
    return .{
        .data = trimmed,
        .width = width,
        .height = height,
        .stride = stride,
    };
}

pub fn solve1(grid: T) !usize {
    const h = grid.height;
    const w = grid.width;
    const pw = w + 2;
    const ph = h + 2;
    const pn = pw * ph;

    var state_buf: [STACK_CAP]u8 = undefined;
    var stack_buf: [STACK_CAP + 1]u16 = undefined;
    const use_heap = pn > STACK_CAP;

    const state = if (use_heap) try alloc.alloc(u8, pn) else state_buf[0..pn];
    defer if (use_heap) alloc.free(state);

    const stack_u16 = if (!use_heap) stack_buf[0 .. pn + 1] else null;
    const stack_u32 = if (use_heap) try alloc.alloc(u32, pn + 1) else null;
    defer if (stack_u32) |st| alloc.free(st);

    @memset(state, 0);

    @memset(state[0..pw], WALL);
    @memset(state[(ph - 1) * pw .. pn], WALL);
    @memset(state[pw + 1 .. pw + 1 + w], FN);
    for (1..w + 1) |c| {
        state[h * pw + c] |= FS;
    }
    for (1..h + 1) |r| {
        const row = r * pw;
        state[row] = WALL;
        state[row + w + 1] = WALL;
        state[row + 1] |= FW;
        state[row + w] |= FE;
    }

    for (0..h) |r| {
        const src_off = r * grid.stride;
        const dst_row = (r + 1) * pw + 1;
        for (0..w) |c| {
            const ch = grid.data[src_off + c];
            if (ch == '.') continue;
            const idx = dst_row + c;
            if (ch == '#') {
                state[idx] = WALL;
                state[idx - pw] |= FS;
                state[idx + pw] |= FN;
                state[idx - 1] |= FE;
                state[idx + 1] |= FW;
            } else {
                const m = CHAR_MASK_LUT[ch];
                state[idx] = m | ((~m & 0xF) << 4);
                state[idx - pw] |= if ((m & N) != 0) S else FS;
                state[idx + pw] |= if ((m & S) != 0) N else FN;
                state[idx - 1] |= if ((m & W) != 0) E else FE;
                state[idx + 1] |= if ((m & E) != 0) W else FW;
            }
        }
    }

    if (stack_u16) |stack| {
        var sp: usize = 0;
        for (1..h + 1) |r| {
            const row = r * pw;
            for (row + 1..row + 1 + w) |idx| {
                const old = state[idx];
                const fin = FINALIZE_OR_SELF[old];
                state[idx] = fin;
                stack[sp] = @intCast(idx);
                sp += @intFromBool(fin != old);
            }
        }

        while (sp > 0) {
            sp -= 1;
            const u: usize = stack[sp];
            const r = state[u];

            {
                const ni = u - pw;
                const bit: u8 = if ((r & N) != 0) S else FS;
                const ns = state[ni] | bit;
                const fin = FINALIZE_OR_SELF[ns];
                state[ni] = fin;
                stack[sp] = @intCast(ni);
                sp += @intFromBool(fin != ns);
            }
            {
                const ni = u + pw;
                const bit: u8 = if ((r & S) != 0) N else FN;
                const ns = state[ni] | bit;
                const fin = FINALIZE_OR_SELF[ns];
                state[ni] = fin;
                stack[sp] = @intCast(ni);
                sp += @intFromBool(fin != ns);
            }
            {
                const ni = u - 1;
                const bit: u8 = if ((r & W) != 0) E else FE;
                const ns = state[ni] | bit;
                const fin = FINALIZE_OR_SELF[ns];
                state[ni] = fin;
                stack[sp] = @intCast(ni);
                sp += @intFromBool(fin != ns);
            }
            {
                const ni = u + 1;
                const bit: u8 = if ((r & E) != 0) W else FW;
                const ns = state[ni] | bit;
                const fin = FINALIZE_OR_SELF[ns];
                state[ni] = fin;
                stack[sp] = @intCast(ni);
                sp += @intFromBool(fin != ns);
            }
        }
    } else {
        const stack = stack_u32.?;
        var sp: usize = 0;
        for (1..h + 1) |r| {
            const row = r * pw;
            for (row + 1..row + 1 + w) |idx| {
                const old = state[idx];
                const fin = FINALIZE_OR_SELF[old];
                state[idx] = fin;
                stack[sp] = @intCast(idx);
                sp += @intFromBool(fin != old);
            }
        }

        while (sp > 0) {
            sp -= 1;
            const u: usize = stack[sp];
            const r = state[u];

            inline for (.{
                .{ -@as(isize, @intCast(pw)), N, S, FS },
                .{ @as(isize, @intCast(pw)), S, N, FN },
                .{ @as(isize, -1), W, E, FE },
                .{ @as(isize, 1), E, W, FW },
            }) |dir_info| {
                const ni: usize = @intCast(@as(isize, @intCast(u)) + dir_info[0]);
                const bit: u8 = if ((r & dir_info[1]) != 0) dir_info[2] else dir_info[3];
                const ns = state[ni] | bit;
                const fin = FINALIZE_OR_SELF[ns];
                state[ni] = fin;
                stack[sp] = @intCast(ni);
                sp += @intFromBool(fin != ns);
            }
        }
    }

    var total: u64 = 0;
    for (0..h) |r| {
        const row = (r + 1) * pw + 1;
        var factor: u64 = 1 + @as(u64, r);
        for (0..w) |c| {
            const weight = WEIGHT_LUT[state[row + c]];
            total += @as(u64, weight) * factor;
            factor += 1000;
        }
    }
    return @intCast(total);
}

fn Solver2(comptime Idx: type) type {
    const Chain = struct {
        end: Idx,
        len: Idx,
    };
    const UndoState = struct { idx: Idx, val: u8 };
    const UndoChain = struct { idx: Idx, val: Chain };

    return struct {
        const Self = @This();

        pw: usize,
        pn: usize,
        total_traces: Idx,
        solved_count: u32,
        state: []u8,
        chain: []Chain,
        stack: []Idx,
        sp: usize,

        undo_state: std.ArrayList(UndoState),
        undo_chain: std.ArrayList(UndoChain),

        const Checkpoint = struct {
            state_len: usize,
            chain_len: usize,
            solved_count: u32,
        };

        fn checkpoint(self: *const Self) Checkpoint {
            return .{
                .state_len = self.undo_state.items.len,
                .chain_len = self.undo_chain.items.len,
                .solved_count = self.solved_count,
            };
        }

        fn rollback(self: *Self, cp: Checkpoint) void {
            while (self.undo_state.items.len > cp.state_len) {
                const e = self.undo_state.pop().?;
                self.state[e.idx] = e.val;
            }
            while (self.undo_chain.items.len > cp.chain_len) {
                const e = self.undo_chain.pop().?;
                self.chain[e.idx] = e.val;
            }
            self.solved_count = cp.solved_count;
            self.sp = 0;
        }

        inline fn writeState(self: *Self, comptime rec: bool, idx: usize, old: u8, new_val: u8) !void {
            if (rec) {
                try self.undo_state.append(alloc, .{ .idx = @intCast(idx), .val = old });
                if (WEIGHT_LUT[old] == 0 and WEIGHT_LUT[new_val] != 0) {
                    self.solved_count += 1;
                }
            }
            self.state[idx] = new_val;
        }

        inline fn writeChain(self: *Self, comptime rec: bool, idx: usize, new_val: Chain) !void {
            if (rec) {
                try self.undo_chain.append(alloc, .{ .idx = @intCast(idx), .val = self.chain[idx] });
            }
            self.chain[idx] = new_val;
        }

        inline fn mergeChains(self: *Self, comptime rec: bool, comptime push_forb: bool, u: usize, v: usize) !bool {
            const cu = self.chain[u];
            const cv = self.chain[v];
            const eu: usize = cu.end;
            const ev: usize = cv.end;
            if (eu == v) {
                if (cu.len < self.total_traces) return false;
            } else {
                const new_len: Idx = cu.len + cv.len;
                try self.writeChain(rec, eu, .{ .end = @intCast(ev), .len = new_len });
                try self.writeChain(rec, ev, .{ .end = @intCast(eu), .len = new_len });

                if (new_len >= 4 and new_len < self.total_traces) {
                    const ad = if (ev > eu) ev - eu else eu - ev;
                    if (ad == 1 or ad == self.pw) {
                        const fbit: u8, const opp_fbit: u8 = if (ev == eu + 1)
                            .{ FE, FW }
                        else if (eu == ev + 1)
                            .{ FW, FE }
                        else if (ev == eu + self.pw)
                            .{ FS, FN }
                        else
                            .{ FN, FS };

                        if (push_forb) {
                            if (!try self.setForbEdge(rec, eu, ev, fbit, opp_fbit)) return false;
                        } else {
                            self.state[eu] |= fbit;
                            self.state[ev] |= opp_fbit;
                        }
                    }
                }
            }
            return true;
        }

        inline fn setForbEdge(self: *Self, comptime rec: bool, u: usize, v: usize, fbit: u8, opp_fbit: u8) !bool {
            const su = self.state[u];
            if ((su & fbit) != 0) return true;
            const nu = su | fbit;
            const ru = READY_LUT[nu];
            if (ru == 3) return false;

            const sv = self.state[v];
            const nv = sv | opp_fbit;
            const rv = READY_LUT[nv];
            if (rv == 3) return false;

            try self.writeState(rec, u, su, nu);
            self.stack[self.sp] = @intCast(u);
            self.sp += @intFromBool(READY_LUT[su] == 0 and ru != 0);

            if (nv != sv) {
                try self.writeState(rec, v, sv, nv);
                self.stack[self.sp] = @intCast(v);
                self.sp += @intFromBool(READY_LUT[sv] == 0 and rv != 0);
            }
            return true;
        }

        inline fn setReqEdge(self: *Self, comptime rec: bool, u: usize, v: usize, rbit: u8, opp_rbit: u8) !bool {
            const su = self.state[u];
            if ((su & rbit) != 0) return true;
            const nu = su | rbit;
            const ru = READY_LUT[nu];
            if (ru == 3) return false;

            const sv = self.state[v];
            const nv = sv | opp_rbit;
            const rv = READY_LUT[nv];
            if (rv == 3) return false;

            try self.writeState(rec, u, su, nu);
            self.stack[self.sp] = @intCast(u);
            self.sp += @intFromBool(READY_LUT[su] == 0 and ru != 0);

            try self.writeState(rec, v, sv, nv);
            self.stack[self.sp] = @intCast(v);
            self.sp += @intFromBool(READY_LUT[sv] == 0 and rv != 0);

            return self.mergeChains(rec, true, u, v);
        }

        inline fn pushForbNeighbor(self: *Self, comptime rec: bool, v: usize, opp_fbit: u8) !bool {
            const sv = self.state[v];
            const nv = sv | opp_fbit;
            if (nv != sv) {
                const rv = READY_LUT[nv];
                if (rv == 3) return false;
                try self.writeState(rec, v, sv, nv);
                self.stack[self.sp] = @intCast(v);
                self.sp += @intFromBool(READY_LUT[sv] == 0 and rv != 0);
            }
            return true;
        }

        inline fn pushReqNeighbor(self: *Self, comptime rec: bool, u: usize, v: usize, opp_rbit: u8) !bool {
            const sv = self.state[v];
            const nv = sv | opp_rbit;
            const rv = READY_LUT[nv];
            if (rv == 3) return false;
            try self.writeState(rec, v, sv, nv);
            self.stack[self.sp] = @intCast(v);
            self.sp += @intFromBool(READY_LUT[sv] == 0 and rv != 0);
            return self.mergeChains(rec, true, u, v);
        }

        fn propagate(self: *Self, comptime rec: bool) !bool {
            const pw = self.pw;
            while (self.sp > 0) {
                self.sp -= 1;
                const u: usize = self.stack[self.sp];
                const s = self.state[u];
                const action = READY_LUT[s];
                if (action == 1) {
                    const to_forb = (~(s | (s >> 4))) & 0xF;
                    try self.writeState(rec, u, s, s | (to_forb << 4));
                    if ((to_forb & N) != 0 and !try self.pushForbNeighbor(rec, u - pw, FS)) return false;
                    if ((to_forb & E) != 0 and !try self.pushForbNeighbor(rec, u + 1, FW)) return false;
                    if ((to_forb & S) != 0 and !try self.pushForbNeighbor(rec, u + pw, FN)) return false;
                    if ((to_forb & W) != 0 and !try self.pushForbNeighbor(rec, u - 1, FE)) return false;
                } else if (action == 2) {
                    const to_req = (~(s | (s >> 4))) & 0xF;
                    try self.writeState(rec, u, s, s | to_req);
                    if ((to_req & N) != 0 and !try self.pushReqNeighbor(rec, u, u - pw, S)) return false;
                    if ((to_req & E) != 0 and !try self.pushReqNeighbor(rec, u, u + 1, W)) return false;
                    if ((to_req & S) != 0 and !try self.pushReqNeighbor(rec, u, u + pw, N)) return false;
                    if ((to_req & W) != 0 and !try self.pushReqNeighbor(rec, u, u - 1, E)) return false;
                } else if (action == 3) {
                    return false;
                }
            }
            return true;
        }

        fn search(self: *Self) anyerror!bool {
            if (self.solved_count == self.total_traces) return true;

            var best_u: usize = 0;
            var best_unk: u8 = 5;
            for (0..self.pn) |u| {
                const s = self.state[u];
                if (s != WALL and WEIGHT_LUT[s] == 0) {
                    const known: u4 = @truncate((s & 0xF) | (s >> 4));
                    const unk: u8 = 4 - @as(u8, @popCount(known));
                    if (unk < best_unk) {
                        best_unk = unk;
                        best_u = u;
                        if (unk == 2) break;
                    }
                }
            }
            if (best_unk == 5) return self.solved_count == self.total_traces;

            const u = best_u;
            const s = self.state[u];
            const unk_mask = (~(s | (s >> 4))) & 0xF;
            const pw = self.pw;

            const v: usize, const rbit: u8, const opp_rbit: u8, const fbit: u8, const opp_fbit: u8 =
                if ((unk_mask & N) != 0)
                    .{ u - pw, N, S, FN, FS }
                else if ((unk_mask & E) != 0)
                    .{ u + 1, E, W, FE, FW }
                else if ((unk_mask & S) != 0)
                    .{ u + pw, S, N, FS, FN }
                else
                    .{ u - 1, W, E, FW, FE };

            {
                const cp = self.checkpoint();
                if (try self.setReqEdge(true, u, v, rbit, opp_rbit) and try self.propagate(true)) {
                    if (try self.search()) return true;
                }
                self.rollback(cp);
            }
            {
                const cp = self.checkpoint();
                if (try self.setForbEdge(true, u, v, fbit, opp_fbit) and try self.propagate(true)) {
                    if (try self.search()) return true;
                }
                self.rollback(cp);
            }
            return false;
        }

        fn run(grid: T) !usize {
            const h = grid.height;
            const w = grid.width;
            const pw = w + 2;
            const ph = h + 2;
            const pn = pw * ph;

            var state_buf: [STACK_CAP]u8 = undefined;
            var chain_buf: [STACK_CAP]Chain = undefined;
            var stack_buf: [STACK_CAP + 1]Idx = undefined;
            const use_heap = pn > STACK_CAP;

            const state = if (use_heap) try alloc.alloc(u8, pn) else state_buf[0..pn];
            defer if (use_heap) alloc.free(state);
            const chain = if (use_heap) try alloc.alloc(Chain, pn) else chain_buf[0..pn];
            defer if (use_heap) alloc.free(chain);
            const stack = if (use_heap) try alloc.alloc(Idx, pn + 1) else stack_buf[0 .. pn + 1];
            defer if (use_heap) alloc.free(stack);

            @memset(state, 0);
            for (0..pn) |i| {
                chain[i] = .{ .end = @intCast(i), .len = 1 };
            }

            @memset(state[0..pw], WALL);
            @memset(state[(ph - 1) * pw .. pn], WALL);
            @memset(state[pw + 1 .. pw + 1 + w], FN);
            for (1..w + 1) |c| {
                state[h * pw + c] |= FS;
            }
            for (1..h + 1) |r| {
                const row = r * pw;
                state[row] = WALL;
                state[row + w + 1] = WALL;
                state[row + 1] |= FW;
                state[row + w] |= FE;
            }

            const wall_count = std.mem.count(u8, grid.data, "#");
            var s = Self{
                .pw = pw,
                .pn = pn,
                .total_traces = @intCast(h * w - wall_count),
                .solved_count = 0,
                .state = state,
                .chain = chain,
                .stack = stack,
                .sp = 0,
                .undo_state = .empty,
                .undo_chain = .empty,
            };
            defer {
                s.undo_state.deinit(alloc);
                s.undo_chain.deinit(alloc);
            }

            // Single pass over input grid for walls and known tiles
            for (0..h) |r| {
                const src_off = r * grid.stride;
                const dst_row = (r + 1) * pw + 1;
                for (0..w) |c| {
                    const ch = grid.data[src_off + c];
                    if (ch == '.') continue;
                    const u = dst_row + c;
                    if (ch == '#') {
                        state[u] = WALL;
                        state[u - pw] |= FS;
                        state[u + pw] |= FN;
                        state[u - 1] |= FE;
                        state[u + 1] |= FW;
                    } else {
                        const m = CHAR_MASK_LUT[ch];
                        state[u] = m | ((~m & 0xF) << 4);
                        if ((m & N) != 0) {
                            const v = u - pw;
                            if ((state[v] & S) == 0) {
                                state[v] |= S;
                                if (!try s.mergeChains(false, false, u, v)) return error.Unsolvable;
                            }
                        } else {
                            state[u - pw] |= FS;
                        }
                        if ((m & E) != 0) {
                            const v = u + 1;
                            if ((state[v] & W) == 0) {
                                state[v] |= W;
                                if (!try s.mergeChains(false, false, u, v)) return error.Unsolvable;
                            }
                        } else {
                            state[u + 1] |= FW;
                        }
                        if ((m & S) != 0) {
                            const v = u + pw;
                            if ((state[v] & N) == 0) {
                                state[v] |= N;
                                if (!try s.mergeChains(false, false, u, v)) return error.Unsolvable;
                            }
                        } else {
                            state[u + pw] |= FN;
                        }
                        if ((m & W) != 0) {
                            const v = u - 1;
                            if ((state[v] & E) == 0) {
                                state[v] |= E;
                                if (!try s.mergeChains(false, false, u, v)) return error.Unsolvable;
                            }
                        } else {
                            state[u - 1] |= FE;
                        }
                    }
                }
            }

            // Push all cells that are ready after initial pass
            for (1..h + 1) |r| {
                const row = r * pw;
                for (row + 1..row + 1 + w) |idx| {
                    const act = READY_LUT[state[idx]];
                    if (act == 3) return error.Unsolvable;
                    s.stack[s.sp] = @intCast(idx);
                    s.sp += @intFromBool(act != 0);
                }
            }

            if (!try s.propagate(false)) return error.Unsolvable;

            var solved: u32 = 0;
            var total: u64 = 0;
            for (0..h) |r| {
                const row = (r + 1) * pw + 1;
                var factor: u64 = 1 + @as(u64, r);
                for (0..w) |c| {
                    const weight = WEIGHT_LUT[state[row + c]];
                    solved += @intFromBool(weight != 0);
                    total += @as(u64, weight) * factor;
                    factor += 1000;
                }
            }

            if (solved < s.total_traces) {
                s.solved_count = solved;
                if (!try s.search()) return error.Unsolvable;
                total = 0;
                for (0..h) |r| {
                    const row = (r + 1) * pw + 1;
                    var factor: u64 = 1 + @as(u64, r);
                    for (0..w) |c| {
                        const weight = WEIGHT_LUT[state[row + c]];
                        total += @as(u64, weight) * factor;
                        factor += 1000;
                    }
                }
            }

            return @intCast(total);
        }
    };
}

pub fn solve2(grid: T) !usize {
    const pn = (grid.width + 2) * (grid.height + 2);
    if (pn <= 65535) {
        return Solver2(u16).run(grid);
    } else {
        return Solver2(u32).run(grid);
    }
}

test "example" {
    const ex1 =
        \\...#..
        \\......
        \\F...F.
        \\L..7..
        \\......
        \\...#..
    ;
    try std.testing.expectEqual(@as(usize, 290521), try solve1(try parse(ex1)));
    try std.testing.expectEqual(@as(usize, 662985), try solve2(try parse(ex1)));

    const ex2 =
        \\F-7
        \\|#|
        \\L-J
    ;
    try std.testing.expectEqual(@as(usize, 50104), try solve1(try parse(ex2)));
    try std.testing.expectEqual(@as(usize, 50104), try solve2(try parse(ex2)));

    const ex3 =
        \\..........
        \\.|.F..|...
        \\..|....-..
        \\...L.F-..J
        \\L...#...-.
        \\.....-...|
        \\..7#L..|..
        \\|.........
        \\..||..-.-.
        \\..........
    ;
    try std.testing.expectEqual(@as(usize, 1853455), try solve1(try parse(ex3)));
    try std.testing.expectEqual(@as(usize, 2663193), try solve2(try parse(ex3)));
}
