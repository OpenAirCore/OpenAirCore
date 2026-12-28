//! UE Non-Access Stratum (NAS) skeleton.

const common = @import("common");
const lifecycle = common.lifecycle;

/// UE NAS registration state.
pub const Nas = struct {
    lifecycle: lifecycle.Lifecycle = .{},
    /// Background thread corresponding to the O5G UE NAS task context.
    worker: common.thread.Worker,
    registered: bool = false,

    /// Initializes NAS.
    pub fn init() lifecycle.Error!Nas {
        var self = Nas{
            .worker = common.thread.Worker.init("UE_NAS_Task"),
        };
        try self.lifecycle.initialize();
        return self;
    }

    /// Stops the NAS task and releases NAS resources.
    pub fn deinit(self: *Nas) void {
        self.worker.deinit();
        self.lifecycle.deinitialize();
        self.registered = false;
    }

    /// Starts NAS and its `UE_NAS_Task` OS thread.
    pub fn start(self: *Nas) lifecycle.Error!void {
        try self.lifecycle.start();
        errdefer self.lifecycle.stop() catch {};
        try self.worker.start();
    }

    /// Stops and joins the NAS task thread.
    pub fn stop(self: *Nas) lifecycle.Error!void {
        self.worker.stop();
        try self.lifecycle.stop();
        self.registered = false;
    }

    /// Returns true when NAS is running.
    pub fn isRunning(self: *const Nas) bool {
        return self.lifecycle.isRunning();
    }

    /// Records a successful 5G registration.
    pub fn onRegistrationAccept(self: *Nas) lifecycle.Error!void {
        if (!self.isRunning()) return error.NotStarted;
        self.registered = true;
    }
};
