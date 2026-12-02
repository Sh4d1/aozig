const std = @import("std");
const aozig = @import("aozig");

pub var alloc: std.mem.Allocator = std.heap.page_allocator;

const none: u16 = std.math.maxInt(u16);
const code_space = 26 * 26 * 26;

fn encode(name: *const [3]u8) u16 {
    return @as(u16, name[0] - 'a') * (26 * 26) +
        @as(u16, name[1] - 'a') * 26 +
        @as(u16, name[2] - 'a');
}

const Graph = struct {
    n: usize,
    offsets: []u16,
    edges: []u16,
    code_to_id: []u16,

    fn idOf(self: Graph, comptime name: *const [3]u8) u16 {
        return self.code_to_id[comptime encode(name)];
    }

    fn countPaths(self: Graph, src: u16, dst: u16) !u64 {
        if (src == none or dst == none) return 0;
        const memo = try alloc.alloc(u64, self.n);
        @memset(memo, std.math.maxInt(u64));
        memo[dst] = 1;
        return self.dfs(src, memo);
    }

    fn dfs(self: Graph, u: u16, memo: []u64) u64 {
        if (memo[u] != std.math.maxInt(u64)) return memo[u];
        var sum: u64 = 0;
        const start = self.offsets[u];
        const end = self.offsets[u + 1];
        for (self.edges[start..end]) |v| {
            sum += self.dfs(v, memo);
        }
        memo[u] = sum;
        return sum;
    }
};

const T = Graph;

pub fn parse(input: []const u8) !T {
    const code_to_id = try alloc.alloc(u16, code_space);
    @memset(code_to_id, none);

    // First pass: assign IDs and count edges per node.
    var n: u16 = 0;
    var deg: std.ArrayList(u16) = .empty;
    var total_edges: usize = 0;

    var i: usize = 0;
    while (i < input.len) {
        while (i < input.len and (input[i] == '\n' or input[i] == '\r' or input[i] == ' ')) : (i += 1) {}
        if (i + 3 > input.len) break;
        const src_code = encode(input[i..][0..3]);
        var src_id = code_to_id[src_code];
        if (src_id == none) {
            src_id = n;
            code_to_id[src_code] = src_id;
            n += 1;
            try deg.append(alloc, 0);
        }
        i += 3;
        while (i < input.len and (input[i] == ':' or input[i] == ' ')) : (i += 1) {}
        while (i < input.len and input[i] != '\n' and input[i] != '\r') {
            if (input[i] == ' ') {
                i += 1;
                continue;
            }
            const dst_code = encode(input[i..][0..3]);
            if (code_to_id[dst_code] == none) {
                code_to_id[dst_code] = n;
                n += 1;
                try deg.append(alloc, 0);
            }
            deg.items[src_id] += 1;
            total_edges += 1;
            i += 3;
        }
    }

    const offsets = try alloc.alloc(u16, n + 1);
    var cur: u16 = 0;
    for (0..n) |u| {
        offsets[u] = cur;
        cur += deg.items[u];
    }
    offsets[n] = cur;

    const edges = try alloc.alloc(u16, total_edges);
    const fill = try alloc.dupe(u16, offsets[0..n]);

    // Second pass: populate edges.
    i = 0;
    while (i < input.len) {
        while (i < input.len and (input[i] == '\n' or input[i] == '\r' or input[i] == ' ')) : (i += 1) {}
        if (i + 3 > input.len) break;
        const src_id = code_to_id[encode(input[i..][0..3])];
        i += 3;
        while (i < input.len and (input[i] == ':' or input[i] == ' ')) : (i += 1) {}
        while (i < input.len and input[i] != '\n' and input[i] != '\r') {
            if (input[i] == ' ') {
                i += 1;
                continue;
            }
            const dst_id = code_to_id[encode(input[i..][0..3])];
            edges[fill[src_id]] = dst_id;
            fill[src_id] += 1;
            i += 3;
        }
    }

    return .{
        .n = n,
        .offsets = offsets,
        .edges = edges,
        .code_to_id = code_to_id,
    };
}

pub fn solve1(g: T) !u64 {
    return g.countPaths(g.idOf("you"), g.idOf("out"));
}

pub fn solve2(g: T) !u64 {
    const svr = g.idOf("svr");
    const dac = g.idOf("dac");
    const fft = g.idOf("fft");
    const out = g.idOf("out");
    const dac_to_fft = try g.countPaths(dac, fft);
    if (dac_to_fft != 0) {
        return (try g.countPaths(svr, dac)) * dac_to_fft * (try g.countPaths(fft, out));
    }
    const fft_to_dac = try g.countPaths(fft, dac);
    if (fft_to_dac != 0) {
        return (try g.countPaths(svr, fft)) * fft_to_dac * (try g.countPaths(dac, out));
    }
    return 0;
}

test "example" {
    const input1 =
        \\aaa: you hhh
        \\you: bbb ccc
        \\bbb: ddd eee
        \\ccc: ddd eee fff
        \\ddd: ggg
        \\eee: out
        \\fff: out
        \\ggg: out
        \\hhh: ccc fff iii
        \\iii: out
    ;
    const parsed1 = try parse(input1);
    try std.testing.expectEqual(@as(u64, 5), try solve1(parsed1));

    const input2 =
        \\svr: aaa bbb
        \\aaa: fft
        \\fft: ccc
        \\bbb: tty
        \\tty: ccc
        \\ccc: ddd eee
        \\ddd: hub
        \\hub: fff
        \\eee: dac
        \\dac: fff
        \\fff: ggg hhh
        \\ggg: out
        \\hhh: out
    ;
    const parsed2 = try parse(input2);
    try std.testing.expectEqual(@as(u64, 2), try solve2(parsed2));
}
