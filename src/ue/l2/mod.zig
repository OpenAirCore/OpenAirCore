//! UE Layer 2 skeleton (L1/L3 interface adapters and UL/DL tasks).

const common = @import("common");
const lifecycle = common.lifecycle;

pub const l1_intf = @import("l1_intf.zig");
pub const l3_intf = @import("l3_intf.zig");

/// Top-level UE L2 object.
pub const L2 = struct {
    lifecycle: lifecycle.Lifecycle = .{},
    l1_interface: l1_intf.L1Interface,
    l3_interface: l3_intf.L3Interface,
    /// O5G `UE_L2_UL_Task`: SDAP/PDCP/RLC/MAC uplink processing.
    ul_worker: common.thread.Worker,
    /// O5G `UE_L2_DL_Task`: SDAP/PDCP/RLC/MAC downlink processing.
    dl_worker: common.thread.Worker,

    /// Initializes UE L2 interfaces and task workers.
    pub fn init() lifecycle.Error!L2 {
        var self = L2{
            .l1_interface = try l1_intf.L1Interface.init(),
            .l3_interface = try l3_intf.L3Interface.init(),
            .ul_worker = common.thread.Worker.init("UE_L2_UL_Task"),
            .dl_worker = common.thread.Worker.init("UE_L2_DL_Task"),
        };
        try self.lifecycle.initialize();
        return self;
    }

    /// Stops UE L2 tasks and releases all L2 resources.
    pub fn deinit(self: *L2) void {
        self.dl_worker.deinit();
        self.ul_worker.deinit();
        self.l3_interface.deinit();
        self.l1_interface.deinit();
        self.lifecycle.deinitialize();
    }

    /// Starts UE L2 interfaces and uplink/downlink task threads.
    pub fn start(self: *L2) lifecycle.Error!void {
        try self.lifecycle.start();
        errdefer self.lifecycle.stop() catch {};
        try self.l1_interface.start();
        errdefer self.l1_interface.stop() catch {};
        try self.l3_interface.start();
        errdefer self.l3_interface.stop() catch {};
        try self.ul_worker.start();
        errdefer self.ul_worker.stop();
        try self.dl_worker.start();
    }

    /// Stops and joins all UE L2 task threads in reverse start order.
    pub fn stop(self: *L2) lifecycle.Error!void {
        self.dl_worker.stop();
        self.ul_worker.stop();
        try self.l3_interface.stop();
        try self.l1_interface.stop();
        try self.lifecycle.stop();
    }

    /// Returns true when UE L2 is running.
    pub fn isRunning(self: *const L2) bool {
        return self.lifecycle.isRunning();
    }
};
