//! RAN L2-L1 interface adapter skeleton.
//!
//! The adapter is the L2-side endpoint of the FAPI message exchange with L1.
//! It owns the O5G `RAN_L2_L1I_UL_Task` and `RAN_L2_L1I_DL_Task` threads.

const shared = @import("shared");
const lifecycle = shared.lifecycle;
const fapi = shared.fapi;

/// L2-side FAPI adapter for one cell.
pub const L1Interface = struct {
    lifecycle: lifecycle.Lifecycle = .{},
    ul_worker: shared.thread.Worker,
    dl_worker: shared.thread.Worker,
    last_slot_indication: ?fapi.SlotIndication = null,

    /// Initializes the L1 interface.
    pub fn init() lifecycle.Error!L1Interface {
        var self = L1Interface{
            .ul_worker = shared.thread.Worker.init("RAN_L2_L1I_UL_Task"),
            .dl_worker = shared.thread.Worker.init("RAN_L2_L1I_DL_Task"),
        };
        try self.lifecycle.initialize();
        return self;
    }

    /// Stops interface tasks and releases L1 interface resources.
    pub fn deinit(self: *L1Interface) void {
        self.dl_worker.deinit();
        self.ul_worker.deinit();
        self.lifecycle.deinitialize();
        self.last_slot_indication = null;
    }

    /// Starts the uplink and downlink L1 interface task threads.
    pub fn start(self: *L1Interface) lifecycle.Error!void {
        try self.lifecycle.start();
        errdefer self.lifecycle.stop() catch {};
        try self.ul_worker.start();
        errdefer self.ul_worker.stop();
        try self.dl_worker.start();
    }

    /// Stops and joins the L1 interface task threads.
    pub fn stop(self: *L1Interface) lifecycle.Error!void {
        self.dl_worker.stop();
        self.ul_worker.stop();
        try self.lifecycle.stop();
    }

    /// Returns true when the interface is running.
    pub fn isRunning(self: *const L1Interface) bool {
        return self.lifecycle.isRunning();
    }

    /// Consumes a FAPI slot indication received from L1.
    pub fn onSlotIndication(self: *L1Interface, indication: fapi.SlotIndication) lifecycle.Error!void {
        if (!self.isRunning()) return error.NotStarted;
        self.last_slot_indication = indication;
    }
};
