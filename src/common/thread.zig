//! Reusable OS-thread worker used by CN, RAN and UE protocol tasks.
//!
//! Each worker owns one real OS thread created with `std.Thread.spawn`.
//! Tasks run a cooperative tick loop guarded by an atomic stop flag, and
//! `stop()` always joins the thread so component teardown cannot leak it.

const std = @import("std");
const builtin = @import("builtin");

/// Errors returned when starting a thread worker.
pub const StartError = error{
    AlreadyStarted,
    ThreadSpawnFailed,
};

/// A joinable OS thread running a periodic task loop.
pub const Worker = struct {
    /// Human-readable task name mirroring the O5G thread routine name.
    name: []const u8,
    /// Handle of the running thread, or null when the worker is stopped.
    thread: ?std.Thread = null,
    /// Set by `stop()` and observed by the task loop.
    stop_requested: std.atomic.Value(bool) = std.atomic.Value(bool).init(true),
    /// Number of completed task-loop iterations.
    ticks: std.atomic.Value(u64) = std.atomic.Value(u64).init(0),
    /// OS identifier of the most recently spawned task thread.
    last_thread_id: std.atomic.Value(usize) = std.atomic.Value(usize).init(0),
    /// Delay between task-loop iterations, matching O5G's 1 ms polling pace.
    tick_interval_ns: u64 = std.time.ns_per_ms,

    /// Creates a stopped worker with the given O5G task name.
    pub fn init(name: []const u8) Worker {
        return .{ .name = name };
    }

    /// Spawns the OS thread and starts executing task-loop iterations.
    pub fn start(self: *Worker) StartError!void {
        if (self.thread != null) return error.AlreadyStarted;
        self.stop_requested.store(false, .release);
        self.thread = std.Thread.spawn(.{}, run, .{self}) catch {
            self.stop_requested.store(true, .release);
            return error.ThreadSpawnFailed;
        };
    }

    /// Requests the task loop to exit and joins the OS thread.
    ///
    /// Calling `stop()` on a worker that is already stopped is a no-op.
    pub fn stop(self: *Worker) void {
        self.stop_requested.store(true, .release);
        if (self.thread) |thread| {
            self.thread = null;
            thread.join();
        }
    }

    /// Stops and joins the worker during component teardown.
    pub fn deinit(self: *Worker) void {
        self.stop();
    }

    /// Returns true while an OS thread handle is owned by this worker.
    pub fn isRunning(self: *const Worker) bool {
        return self.thread != null;
    }

    /// Returns the current task-loop iteration counter.
    pub fn tickCount(self: *const Worker) u64 {
        return self.ticks.load(.acquire);
    }

    /// Waits until at least `target` loop iterations have completed.
    ///
    /// Returns false if the counter does not reach `target` before the
    /// millisecond timeout expires. This helper is intended for startup
    /// checks and tests that need to observe real thread progress.
    pub fn waitForTicks(self: *const Worker, target: u64, timeout_ms: u64) bool {
        var waited_ms: u64 = 0;
        while (self.ticks.load(.acquire) < target) {
            if (waited_ms >= timeout_ms) return false;
            pause(std.time.ns_per_ms);
            waited_ms += 1;
        }
        return true;
    }

    fn run(self: *Worker) void {
        self.last_thread_id.store(@intCast(std.Thread.getCurrentId()), .release);
        while (!self.stop_requested.load(.acquire)) {
            _ = self.ticks.fetchAdd(1, .monotonic);
            pause(self.tick_interval_ns);
        }
    }
};

fn pause(nanoseconds: u64) void {
    switch (builtin.os.tag) {
        .linux => {
            var request: std.posix.timespec = .{
                .sec = @intCast(nanoseconds / std.time.ns_per_s),
                .nsec = @intCast(nanoseconds % std.time.ns_per_s),
            };
            _ = std.posix.system.nanosleep(&request, null);
        },
        else => std.Thread.yield() catch {},
    }
}

test "worker runs a real OS thread and joins on stop" {
    var worker = Worker.init("Test_Task");
    defer worker.deinit();

    try worker.start();
    try std.testing.expect(worker.isRunning());
    try std.testing.expect(worker.waitForTicks(2, 1000));

    const main_thread_id: usize = @intCast(std.Thread.getCurrentId());
    const task_thread_id = worker.last_thread_id.load(.acquire);
    try std.testing.expect(task_thread_id != 0);
    try std.testing.expect(task_thread_id != main_thread_id);

    worker.stop();
    try std.testing.expect(!worker.isRunning());
    const ticks_at_stop = worker.tickCount();
    worker.stop();
    pause(2 * std.time.ns_per_ms);
    try std.testing.expectEqual(ticks_at_stop, worker.tickCount());
}

test "worker can be restarted after stop" {
    var worker = Worker.init("Restart_Task");
    defer worker.deinit();

    try worker.start();
    const first_run_ticks = worker.tickCount();
    try std.testing.expect(worker.waitForTicks(first_run_ticks + 1, 1000));
    worker.stop();

    const stopped_ticks = worker.tickCount();
    try worker.start();
    try std.testing.expect(worker.waitForTicks(stopped_ticks + 1, 1000));
    worker.stop();
}

test "worker deinit safely joins a running thread" {
    var worker = Worker.init("Deinit_Task");
    try worker.start();
    try std.testing.expect(worker.isRunning());
    worker.deinit();
    try std.testing.expect(!worker.isRunning());
}
