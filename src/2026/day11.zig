const std = @import("std");
const aozig = @import("aozig");

pub var alloc: std.mem.Allocator = std.heap.page_allocator;

const Op = enum(u8) {
    add,
    sub,
};

const Cond = enum(u8) {
    none,
    lt,
    gt,
};

const Instr = struct {
    op: Op,
    cond: Cond,
    x: i64,
    y: i64,
};

const Pt = struct {
    pos: i64,
    delta: i64,
};

const T = []const Instr;

inline fn parseI64(s: []const u8, idx: *usize) i64 {
    var i = idx.*;
    var neg = false;
    if (s[i] == '-') {
        neg = true;
        i += 1;
    }
    var v: i64 = 0;
    while (i < s.len) {
        const c = s[i] -% '0';
        if (c > 9) break;
        v = v * 10 + c;
        i += 1;
    }
    idx.* = i;
    return if (neg) -v else v;
}

pub fn parse(input: []const u8) !T {
    var list: std.ArrayList(Instr) = .empty;
    try list.ensureTotalCapacity(alloc, 256);

    var i: usize = 0;
    const len = input.len;
    while (i < len) {
        while (i < len and (input[i] == '\n' or input[i] == '\r')) : (i += 1) {}
        if (i >= len) break;

        // Skip "acc = "
        i += 6;

        var op: Op = undefined;
        var x: i64 = undefined;
        if (input[i] == 'a') {
            // "acc + X"
            i += 6;
            op = .add;
            x = parseI64(input, &i);
        } else {
            // "X - acc"
            op = .sub;
            x = parseI64(input, &i);
            i += 6;
        }

        var cond: Cond = .none;
        var y: i64 = 0;
        if (i < len and input[i] == ' ') {
            // " if acc < Y" or " if acc > Y"
            i += 8;
            cond = if (input[i] == '<') .lt else .gt;
            i += 2;
            y = parseI64(input, &i);
        }

        try list.append(alloc, .{
            .op = op,
            .cond = cond,
            .x = x,
            .y = y,
        });
    }
    return list.items;
}

fn run(instrs: T, start: i64) i64 {
    var acc: i64 = start;
    for (instrs) |inst| {
        const take = switch (inst.cond) {
            .none => true,
            .lt => acc < inst.y,
            .gt => acc > inst.y,
        };
        if (take) {
            acc = switch (inst.op) {
                .add => acc + inst.x,
                .sub => inst.x - acc,
            };
        }
    }
    return acc;
}

pub fn solve1(input: T) !i64 {
    return run(input, 2026);
}

const PtList = struct {
    const INLINE_CAP = 512;

    inline_buf: [INLINE_CAP]Pt = undefined,
    heap_buf: []Pt = &.{},
    len: usize = 0,

    fn deinit(self: *PtList) void {
        if (self.heap_buf.len > 0) alloc.free(self.heap_buf);
    }

    inline fn slice(self: *PtList) []Pt {
        return if (self.heap_buf.len > 0) self.heap_buf[0..self.len] else self.inline_buf[0..self.len];
    }

    inline fn constSlice(self: *const PtList) []const Pt {
        return if (self.heap_buf.len > 0) self.heap_buf[0..self.len] else self.inline_buf[0..self.len];
    }

    inline fn clear(self: *PtList) void {
        self.len = 0;
    }

    inline fn ensureCap(self: *PtList, needed: usize) !void {
        const cur_cap = if (self.heap_buf.len > 0) self.heap_buf.len else INLINE_CAP;
        if (needed <= cur_cap) return;
        var new_cap = cur_cap * 2;
        while (new_cap < needed) new_cap *= 2;
        const new_buf = try alloc.alloc(Pt, new_cap);
        @memcpy(new_buf[0..self.len], self.constSlice());
        if (self.heap_buf.len > 0) alloc.free(self.heap_buf);
        self.heap_buf = new_buf;
    }

    inline fn appendAssumeCapacity(self: *PtList, pt: Pt) void {
        if (self.heap_buf.len > 0) {
            self.heap_buf[self.len] = pt;
        } else {
            self.inline_buf[self.len] = pt;
        }
        self.len += 1;
    }
};

const Stream = struct {
    slice: []const Pt,
    idx: usize = 0,
    x: i64 = 0,
    rev: bool = false,
    first: ?Pt = null,
    last: ?Pt = null,

    inline fn next(self: *Stream) ?Pt {
        if (self.first) |p| {
            self.first = null;
            return p;
        }
        if (self.idx < self.slice.len) {
            const k = if (self.rev) self.slice.len - 1 - self.idx else self.idx;
            self.idx += 1;
            const p = self.slice[k];
            if (self.rev) {
                return .{ .pos = self.x - p.pos + 1, .delta = -p.delta };
            } else {
                return .{ .pos = p.pos + self.x, .delta = p.delta };
            }
        }
        if (self.last) |p| {
            self.last = null;
            return p;
        }
        return null;
    }
};

inline fn mergeStreams(out: *PtList, sa: *Stream, sb: *Stream) void {
    var a = sa.next();
    var b = sb.next();
    while (a != null and b != null) {
        const pa = a.?;
        const pb = b.?;
        if (pa.pos < pb.pos) {
            out.appendAssumeCapacity(pa);
            a = sa.next();
        } else if (pb.pos < pa.pos) {
            out.appendAssumeCapacity(pb);
            b = sb.next();
        } else {
            const d = pa.delta + pb.delta;
            if (d != 0) out.appendAssumeCapacity(.{ .pos = pa.pos, .delta = d });
            a = sa.next();
            b = sb.next();
        }
    }
    while (a) |pa| : (a = sa.next()) {
        out.appendAssumeCapacity(pa);
    }
    while (b) |pb| : (b = sb.next()) {
        out.appendAssumeCapacity(pb);
    }
}

pub fn solve2(input: T) !i64 {
    var buf_a: PtList = .{};
    defer buf_a.deinit();
    var buf_b: PtList = .{};
    defer buf_b.deinit();

    var cur: *PtList = &buf_a;
    var nxt: *PtList = &buf_b;

    var base_left: i64 = 1;
    var base_right: i64 = 1;

    for (input) |inst| {
        const pts = cur.slice();
        switch (inst.cond) {
            .none => {
                switch (inst.op) {
                    .add => {
                        for (pts) |*pt| pt.pos += inst.x;
                    },
                    .sub => {
                        const n = pts.len;
                        var l: usize = 0;
                        var r: usize = n;
                        while (l < r) {
                            r -= 1;
                            if (l == r) {
                                pts[l] = .{ .pos = inst.x - pts[l].pos + 1, .delta = -pts[l].delta };
                                break;
                            }
                            const pl = pts[l];
                            const pr = pts[r];
                            pts[l] = .{ .pos = inst.x - pr.pos + 1, .delta = -pr.delta };
                            pts[r] = .{ .pos = inst.x - pl.pos + 1, .delta = -pl.delta };
                            l += 1;
                        }
                        const tmp = base_left;
                        base_left = base_right;
                        base_right = tmp;
                    },
                }
            },
            .lt => {
                const cut = inst.y;
                var mid: usize = 0;
                var val_before: i64 = base_left;
                while (mid < pts.len and pts[mid].pos < cut) : (mid += 1) {
                    val_before += pts[mid].delta;
                }
                var val_at: i64 = val_before;
                var right_start: usize = mid;
                if (mid < pts.len and pts[mid].pos == cut) {
                    val_at += pts[mid].delta;
                    right_start = mid + 1;
                }

                var s_left: Stream = if (inst.op == .add) .{
                    .slice = pts[0..mid],
                    .x = inst.x,
                    .rev = false,
                    .last = if (val_before != 0) .{ .pos = cut + inst.x, .delta = -val_before } else null,
                } else .{
                    .slice = pts[0..mid],
                    .x = inst.x,
                    .rev = true,
                    .first = if (val_before != 0) .{ .pos = inst.x - cut + 1, .delta = val_before } else null,
                };

                var s_right: Stream = .{
                    .slice = pts[right_start..],
                    .first = if (val_at != 0) .{ .pos = cut, .delta = val_at } else null,
                };

                nxt.clear();
                try nxt.ensureCap(pts.len + 2);
                mergeStreams(nxt, &s_left, &s_right);

                if (inst.op == .sub) {
                    base_right += base_left;
                    base_left = 0;
                }

                const tmp = cur;
                cur = nxt;
                nxt = tmp;
            },
            .gt => {
                const cut = inst.y + 1;
                var mid: usize = 0;
                var val_before: i64 = base_left;
                while (mid < pts.len and pts[mid].pos < cut) : (mid += 1) {
                    val_before += pts[mid].delta;
                }
                var val_at: i64 = val_before;
                var right_start: usize = mid;
                if (mid < pts.len and pts[mid].pos == cut) {
                    val_at += pts[mid].delta;
                    right_start = mid + 1;
                }

                var s_left: Stream = .{
                    .slice = pts[0..mid],
                    .last = if (val_before != 0) .{ .pos = cut, .delta = -val_before } else null,
                };

                var s_right: Stream = if (inst.op == .add) .{
                    .slice = pts[right_start..],
                    .x = inst.x,
                    .rev = false,
                    .first = if (val_at != 0) .{ .pos = cut + inst.x, .delta = val_at } else null,
                } else .{
                    .slice = pts[right_start..],
                    .x = inst.x,
                    .rev = true,
                    .last = if (val_at != 0) .{ .pos = inst.x - cut + 1, .delta = -val_at } else null,
                };

                nxt.clear();
                try nxt.ensureCap(pts.len + 2);
                mergeStreams(nxt, &s_left, &s_right);

                if (inst.op == .sub) {
                    base_left += base_right;
                    base_right = 0;
                }

                const tmp = cur;
                cur = nxt;
                nxt = tmp;
            },
        }
    }

    var total: i64 = base_left;
    for (cur.constSlice()) |pt| {
        if (pt.pos <= 2026) {
            total += pt.delta;
        } else {
            break;
        }
    }
    return total;
}

test "example" {
    const input =
        \\acc = acc + 48 if acc < 460
        \\acc = 1538 - acc
        \\acc = 2109 - acc if acc > 1055
        \\acc = acc + 513
        \\acc = acc + -8 if acc > 1554
        \\acc = 3937 - acc
        \\acc = 4773 - acc if acc > 2385
        \\acc = acc + 1 if acc > 2380
        \\acc = 4765 - acc if acc < 2382
        \\acc = acc + -1 if acc < 2384
        \\acc = 4769 - acc if acc < 2385
        \\acc = acc + -359
    ;
    const parsed = try parse(input);
    try std.testing.expectEqual(@as(i64, 3545), try solve1(parsed));
    try std.testing.expectEqual(@as(i64, 40), try solve2(parsed));
}
