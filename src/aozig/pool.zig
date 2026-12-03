const std = @import("std");
const builtin = @import("builtin");

pub const max_workers: usize = 24;

const WorkFn = *const fn (*anyopaque, usize, usize) void;

const WorkerSlot = struct {
    epoch: std.atomic.Value(u32) = .init(0),
    sleeping: std.atomic.Value(u32) = .init(0),
    cpu_id: u16 = 0,
    _pad: [54]u8 = undefined,
};

var initialized: bool = false;
var topology_ready: bool = false;
var target_workers: usize = 1;
var num_workers: usize = 1;
var active_workers: usize = 1;
var work_fn: WorkFn = undefined;
var work_ctx: *anyopaque = undefined;
var has_pinning: bool = false;

var slots: [max_workers]WorkerSlot align(64) = @splat(.{});
var done_count: std.atomic.Value(u32) align(64) = .init(0);
var ready_count: std.atomic.Value(u32) align(64) = .init(0);

fn futexWait(addr: *std.atomic.Value(u32), expected: u32) void {
    if (builtin.os.tag == .linux) {
        const linux = std.os.linux;
        _ = linux.futex_4arg(&addr.raw, .{ .cmd = .WAIT, .private = true }, expected, null);
    } else {
        std.Thread.yield() catch {};
    }
}

fn futexWakeOne(addr: *std.atomic.Value(u32)) void {
    if (builtin.os.tag == .linux) {
        const linux = std.os.linux;
        _ = linux.futex_3arg(&addr.raw, .{ .cmd = .WAKE, .private = true }, 1);
    }
}

fn pinCurrentThread(cpu: u16) void {
    if (builtin.os.tag != .linux) return;
    const linux = std.os.linux;
    const bits_per_word = @bitSizeOf(usize);
    if (cpu >= linux.CPU_SETSIZE) return;
    var set: linux.cpu_set_t = @splat(0);
    set[cpu / bits_per_word] = @as(usize, 1) << @intCast(cpu % bits_per_word);
    linux.sched_setaffinity(0, &set) catch {};
}

fn readSysUint(path_z: [*:0]const u8) ?u32 {
    if (builtin.os.tag != .linux) return null;
    const linux = std.os.linux;
    const rc = linux.open(path_z, .{ .ACCMODE = .RDONLY }, 0);
    if (linux.errno(rc) != .SUCCESS) return null;
    const fd: linux.fd_t = @intCast(rc);
    defer _ = linux.close(fd);
    var buf: [32]u8 = undefined;
    const nrc = linux.read(fd, &buf, buf.len);
    if (linux.errno(nrc) != .SUCCESS) return null;
    var val: u32 = 0;
    var any = false;
    for (buf[0..nrc]) |c| {
        if (c >= '0' and c <= '9') {
            val = val * 10 + (c - '0');
            any = true;
        } else if (any) break;
    }
    return if (any) val else null;
}

fn discoverCpuOrder(n: usize) void {
    if (builtin.os.tag != .linux) {
        for (0..n) |i| slots[i].cpu_id = @intCast(i);
        return;
    }
    const CpuInfo = struct {
        cpu: u16,
        freq: u32,
        is_ht: bool,
    };
    var infos: [max_workers]CpuInfo = undefined;
    var seen_cores: [max_workers]u32 = undefined;
    var num_seen_cores: usize = 0;

    var path_buf: [96]u8 = undefined;
    var ok_any = false;
    for (0..n) |c| {
        const freq_s = std.fmt.bufPrint(path_buf[0 .. path_buf.len - 1], "/sys/devices/system/cpu/cpu{d}/cpufreq/cpuinfo_max_freq", .{c}) catch "";
        const freq = if (freq_s.len > 0) blk: {
            path_buf[freq_s.len] = 0;
            break :blk readSysUint(@ptrCast(&path_buf)) orelse 0;
        } else 0;
        if (freq > 0) ok_any = true;

        const core_s = std.fmt.bufPrint(path_buf[0 .. path_buf.len - 1], "/sys/devices/system/cpu/cpu{d}/topology/core_id", .{c}) catch "";
        const core_id = if (core_s.len > 0) blk: {
            path_buf[core_s.len] = 0;
            break :blk readSysUint(@ptrCast(&path_buf));
        } else null;
        var is_ht = false;
        if (core_id) |cid| {
            ok_any = true;
            for (seen_cores[0..num_seen_cores]) |sc| {
                if (sc == cid) {
                    is_ht = true;
                    break;
                }
            }
            if (!is_ht and num_seen_cores < max_workers) {
                seen_cores[num_seen_cores] = cid;
                num_seen_cores += 1;
            }
        }
        infos[c] = .{ .cpu = @intCast(c), .freq = freq, .is_ht = is_ht };
    }

    // Sort: primary physical cores first, then by highest max frequency;
    // primary cores ascending by cpu id, HT siblings descending so main thread's HT sibling is last.
    for (1..n) |i| {
        const key = infos[i];
        var j = i;
        while (j > 0) : (j -= 1) {
            const prev = infos[j - 1];
            const key_better = if (key.is_ht != prev.is_ht)
                !key.is_ht
            else if (key.freq != prev.freq)
                key.freq > prev.freq
            else if (key.is_ht)
                key.cpu > prev.cpu
            else
                key.cpu < prev.cpu;
            if (!key_better) break;
            infos[j] = prev;
        }
        infos[j] = key;
    }

    for (0..n) |i| slots[i].cpu_id = infos[i].cpu;
    has_pinning = ok_any;
}

fn workerMain(tid: usize) void {
    if (has_pinning) pinCurrentThread(slots[tid].cpu_id);
    _ = ready_count.fetchAdd(1, .release);
    var my_epoch: u32 = 0;
    const slot = &slots[tid];
    while (true) {
        var cur = slot.epoch.load(.acquire);
        if (cur == my_epoch) {
            var spins: u32 = 0;
            while (spins < 40_000) : (spins += 1) {
                std.atomic.spinLoopHint();
                cur = slot.epoch.load(.acquire);
                if (cur != my_epoch) break;
            }
            if (cur == my_epoch) {
                slot.sleeping.store(1, .seq_cst);
                cur = slot.epoch.load(.seq_cst);
                if (cur == my_epoch) {
                    futexWait(&slot.epoch, my_epoch);
                }
                slot.sleeping.store(0, .release);
                continue;
            }
        }
        my_epoch = cur;
        work_fn(work_ctx, tid, active_workers);
        _ = done_count.fetchAdd(1, .release);
    }
}

pub fn pinMain() void {
    if (!topology_ready) {
        topology_ready = true;
        const cpus = std.Thread.getCpuCount() catch 1;
        target_workers = @min(max_workers, @max(1, cpus));
        discoverCpuOrder(target_workers);
        if (has_pinning) pinCurrentThread(slots[0].cpu_id);
    }
}

pub fn ensureInit() usize {
    if (!initialized) {
        initialized = true;
        pinMain();
        var spawned: usize = 0;
        for (1..target_workers) |tid| {
            const t = std.Thread.spawn(.{}, workerMain, .{tid}) catch break;
            t.detach();
            spawned += 1;
        }
        num_workers = spawned + 1;
        while (ready_count.load(.acquire) < spawned) {
            std.atomic.spinLoopHint();
        }
    }
    return num_workers;
}

pub fn workerCount() usize {
    return ensureInit();
}

/// Run `func(ctx, worker_id, n_workers)` across all pool workers (including the calling thread as worker 0).
pub fn run(ctx: anytype, comptime func: fn (@TypeOf(ctx), usize, usize) void) void {
    runLimited(max_workers, ctx, func);
}

/// Run `func(ctx, worker_id, n_workers)` across up to `max_threads` workers.
pub fn runLimited(max_threads: usize, ctx: anytype, comptime func: fn (@TypeOf(ctx), usize, usize) void) void {
    const Ctx = @TypeOf(ctx);
    const total = ensureInit();
    const use = @min(max_threads, total);
    if (use <= 1) {
        func(ctx, 0, 1);
        return;
    }

    const Wrapper = struct {
        fn call(raw: *anyopaque, tid: usize, n: usize) void {
            const typed: *Ctx = @ptrCast(@alignCast(raw));
            func(typed.*, tid, n);
        }
    };

    var ctx_copy = ctx;
    work_fn = Wrapper.call;
    work_ctx = @ptrCast(&ctx_copy);
    active_workers = use;
    done_count.store(0, .monotonic);

    for (1..use) |tid| {
        const slot = &slots[tid];
        _ = slot.epoch.fetchAdd(1, .seq_cst);
        if (slot.sleeping.load(.seq_cst) != 0) {
            futexWakeOne(&slot.epoch);
        }
    }

    func(ctx_copy, 0, use);

    const waiters: u32 = @intCast(use - 1);
    while (done_count.load(.acquire) < waiters) {
        std.atomic.spinLoopHint();
    }
}
