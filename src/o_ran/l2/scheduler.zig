//! RAN Layer 2 MAC scheduler skeleton.
//!
//! Owns the O5G `RAN_L2_FS_0_MSCH_SCH_Task` and
//! `RAN_L2_FS_0_MSCH_ALG_Task` scheduling/algorithm threads.

const shared = @import("shared");
const lifecycle = shared.lifecycle;

/// MAC scheduler component.
pub const Scheduler = struct {
    lifecycle: lifecycle.Lifecycle = .{},
    sched_worker: shared.thread.Worker,
    alg_worker: shared.thread.Worker,

    /// Initializes the scheduler component.
    pub fn init() lifecycle.Error!Scheduler {
        var self = Scheduler{
            .sched_worker = shared.thread.Worker.init("RAN_L2_FS_0_MSCH_SCH_Task"),
            .alg_worker = shared.thread.Worker.init("RAN_L2_FS_0_MSCH_ALG_Task"),
        };
        try self.lifecycle.initialize();
        return self;
    }

    /// Stops scheduler threads and releases resources.
    pub fn deinit(self: *Scheduler) void {
        self.alg_worker.deinit();
        self.sched_worker.deinit();
        self.lifecycle.deinitialize();
    }

    /// Starts the scheduling and algorithm task threads.
    pub fn start(self: *Scheduler) lifecycle.Error!void {
        try self.lifecycle.start();
        errdefer self.lifecycle.stop() catch {};
        try self.sched_worker.start();
        errdefer self.sched_worker.stop();
        try self.alg_worker.start();
    }

    /// Stops and joins the scheduling and algorithm task threads.
    pub fn stop(self: *Scheduler) lifecycle.Error!void {
        self.alg_worker.stop();
        self.sched_worker.stop();
        try self.lifecycle.stop();
    }

    /// Returns true when the scheduler is running.
    pub fn isRunning(self: *const Scheduler) bool {
        return self.lifecycle.isRunning();
    }
};
