const std = @import("std");

pub var alloc: std.mem.Allocator = std.heap.page_allocator;

const NUM_WIRES: usize = 36 * 36 * 36; // 46656
const X_START: u16 = 33 * 1296;
const Y_START: u16 = 34 * 1296;
const Z_START: u16 = 35 * 1296;
const X00: u16 = X_START;
const Y00: u16 = Y_START;

const Op = enum(u2) {
    @"and" = 0,
    @"or" = 1,
    xor = 2,
};

const Gate = struct {
    in1: u16,
    in2: u16,
    out: u16,
    op: Op,
};

const Circuit = struct {
    init_vals: []const u8,
    wire_gate: []const u16,
    used_in_op: []const u8,
    gates: []const Gate,
    max_z_bit: u8,
    max_z_code: u16,
};

const T = Circuit;

inline fn charVal(c: u8) u16 {
    return if (c <= '9') @as(u16, c - '0') else @as(u16, c - 'a' + 10);
}

inline fn valChar(v: u16) u8 {
    return if (v < 10) @as(u8, @intCast(v)) + '0' else @as(u8, @intCast(v - 10)) + 'a';
}

inline fn encodeWire(s: []const u8) u16 {
    return charVal(s[0]) * 1296 + charVal(s[1]) * 36 + charVal(s[2]);
}

inline fn isZ(code: u16) bool {
    return code >= Z_START;
}

inline fn isXY(code: u16) bool {
    return code >= X_START and code < Z_START;
}

pub fn parse(input: []const u8) !T {
    const init_vals = try alloc.alloc(u8, NUM_WIRES);
    @memset(init_vals, 2);
    const wire_gate = try alloc.alloc(u16, NUM_WIRES);
    @memset(wire_gate, 0xFFFF);
    const used_in_op = try alloc.alloc(u8, NUM_WIRES);
    @memset(used_in_op, 0);

    var i: usize = 0;
    // Section 1: initial wire values (e.g. "x00: 1")
    while (i < input.len) {
        if (input[i] == '\r') {
            i += 1;
            continue;
        }
        if (input[i] == '\n') {
            i += 1;
            break;
        }
        const code = encodeWire(input[i .. i + 3]);
        const val = input[i + 5] - '0';
        init_vals[code] = val;
        i += 6;
        while (i < input.len and input[i] == '\r') : (i += 1) {}
        if (i < input.len and input[i] == '\n') i += 1;
    }

    // Section 2: gates (e.g. "ntg XOR fgs -> mjb")
    var gates: std.ArrayList(Gate) = .empty;
    var max_z_bit: u8 = 0;
    var max_z_code: u16 = 0;

    while (i < input.len) {
        while (i < input.len and (input[i] == '\n' or input[i] == '\r')) : (i += 1) {}
        if (i >= input.len) break;

        const in1 = encodeWire(input[i .. i + 3]);
        i += 4; // skip "in1 "
        var op: Op = undefined;
        if (input[i] == 'O') {
            op = .@"or";
            i += 3; // skip "OR "
        } else if (input[i] == 'A') {
            op = .@"and";
            i += 4; // skip "AND "
        } else {
            op = .xor;
            i += 4; // skip "XOR "
        }
        const in2 = encodeWire(input[i .. i + 3]);
        i += 7; // skip "in2 -> "
        const out = encodeWire(input[i .. i + 3]);
        const z_d0 = input[i + 1];
        const z_d1 = input[i + 2];
        i += 3;

        const g_idx: u16 = @intCast(gates.items.len);
        try gates.append(alloc, .{ .in1 = in1, .in2 = in2, .out = out, .op = op });
        wire_gate[out] = g_idx;
        const op_bit = @as(u8, 1) << @backingInt(op);
        used_in_op[in1] |= op_bit;
        used_in_op[in2] |= op_bit;

        if (isZ(out)) {
            const bit: u8 = (z_d0 - '0') * 10 + (z_d1 - '0');
            if (bit >= max_z_bit) {
                max_z_bit = bit;
                max_z_code = out;
            }
        }
    }

    return .{
        .init_vals = init_vals,
        .wire_gate = wire_gate,
        .used_in_op = used_in_op,
        .gates = try gates.toOwnedSlice(alloc),
        .max_z_bit = max_z_bit,
        .max_z_code = max_z_code,
    };
}

fn eval(wire: u16, vals: []u8, wire_gate: []const u16, gates: []const Gate) u1 {
    const v = vals[wire];
    if (v < 2) return @intCast(v);
    const g = gates[wire_gate[wire]];
    const a = eval(g.in1, vals, wire_gate, gates);
    const b = eval(g.in2, vals, wire_gate, gates);
    const res: u1 = switch (g.op) {
        .@"and" => a & b,
        .@"or" => a | b,
        .xor => a ^ b,
    };
    vals[wire] = res;
    return res;
}

pub fn solve1(c: T) !u64 {
    const vals = try alloc.alloc(u8, NUM_WIRES);
    @memcpy(vals, c.init_vals);

    var ans: u64 = 0;
    for (0..@as(usize, c.max_z_bit) + 1) |bit| {
        const z_code: u16 = Z_START + @as(u16, @intCast(bit / 10)) * 36 + @as(u16, @intCast(bit % 10));
        if (c.wire_gate[z_code] != 0xFFFF or vals[z_code] < 2) {
            const bit_val = eval(z_code, vals, c.wire_gate, c.gates);
            ans |= @as(u64, bit_val) << @intCast(bit);
        }
    }
    return ans;
}

pub fn solve2(c: T) ![]const u8 {
    var bad_buf: [16]u16 = undefined;
    var bad_len: usize = 0;

    const xor_bit: u8 = @as(u8, 1) << @backingInt(Op.xor);
    const or_bit: u8 = @as(u8, 1) << @backingInt(Op.@"or");

    for (c.gates) |g| {
        const is_xy = isXY(g.in1) or isXY(g.in2);
        const is_00 = (g.in1 == X00 or g.in1 == Y00);
        const out_is_z = isZ(g.out);

        var is_bad = false;
        if (out_is_z and g.out != c.max_z_code and g.op != .xor) {
            is_bad = true;
        } else if (g.op == .xor and !is_xy and !out_is_z) {
            is_bad = true;
        } else if (g.op == .xor and is_xy and !is_00 and (c.used_in_op[g.out] & xor_bit) == 0) {
            is_bad = true;
        } else if (g.op == .@"and" and !is_00 and (c.used_in_op[g.out] & or_bit) == 0) {
            is_bad = true;
        }

        if (is_bad) {
            var dup = false;
            for (bad_buf[0..bad_len]) |prev| {
                if (prev == g.out) {
                    dup = true;
                    break;
                }
            }
            if (!dup and bad_len < bad_buf.len) {
                bad_buf[bad_len] = g.out;
                bad_len += 1;
            }
        }
    }

    if (bad_len == 0) return "";
    std.mem.sortUnstable(u16, bad_buf[0..bad_len], {}, std.sort.asc(u16));

    const out = try alloc.alloc(u8, bad_len * 4 - 1);
    for (bad_buf[0..bad_len], 0..) |code, idx| {
        if (idx > 0) out[idx * 4 - 1] = ',';
        out[idx * 4] = valChar(code / 1296);
        out[idx * 4 + 1] = valChar((code / 36) % 36);
        out[idx * 4 + 2] = valChar(code % 36);
    }
    return out;
}

test "example" {
    const input =
        \\x00: 1
        \\x01: 0
        \\x02: 1
        \\x03: 1
        \\x04: 0
        \\y00: 1
        \\y01: 1
        \\y02: 1
        \\y03: 1
        \\y04: 1
        \\
        \\ntg XOR fgs -> mjb
        \\y02 OR x01 -> tnw
        \\kwq OR kpj -> z05
        \\x00 OR x03 -> fst
        \\tgd XOR rvg -> z01
        \\vdt OR tnw -> bfw
        \\bfw AND frj -> z10
        \\ffh OR nrd -> bqk
        \\y00 AND y03 -> djm
        \\y03 OR y00 -> psh
        \\bqk OR frj -> z08
        \\tnw OR fst -> frj
        \\gnj AND tgd -> z11
        \\bfw XOR mjb -> z00
        \\x03 OR x00 -> vdt
        \\gnj AND wpb -> z02
        \\x04 AND y00 -> kjc
        \\djm OR pbm -> qhw
        \\nrd AND vdt -> hwm
        \\kjc AND fst -> rvg
        \\y04 OR y02 -> fgs
        \\y01 AND x02 -> pbm
        \\ntg OR kjc -> kwq
        \\psh XOR fgs -> tgd
        \\qhw XOR tgd -> z09
        \\pbm OR djm -> kpj
        \\x03 XOR y03 -> ffh
        \\x00 XOR y04 -> ntg
        \\bfw OR bqk -> z06
        \\nrd XOR fgs -> wpb
        \\frj XOR qhw -> z04
        \\bqk OR frj -> z07
        \\y03 OR x01 -> nrd
        \\hwm AND bqk -> z03
        \\tgd XOR rvg -> z12
        \\tnw OR pbm -> gnj
    ;
    const parsed = try parse(input);
    try std.testing.expectEqual(@as(u64, 2024), try solve1(parsed));
}
