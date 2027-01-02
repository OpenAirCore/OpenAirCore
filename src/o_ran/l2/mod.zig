//! RAN Layer 2 skeleton.
//!
//! Organizes L2 as independent Zig modules matching the O5G layer split:
//! SDAP, PDCP, RLC, MAC, scheduler and the L1/L3 interface adapters. The
//! O5G `fs_0` high/low uplink/downlink task threads are owned here.

const shared = @import("shared");
const lifecycle = shared.lifecycle;

pub const l1_intf = @import("l1_intf.zig");
pub const l3_intf = @import("l3_intf.zig");
pub const mac = @import("mac.zig");
pub const pdcp = @import("pdcp.zig");
pub const rlc = @import("rlc.zig");
pub const scheduler = @import("scheduler.zig");
pub const sdap = @import("sdap.zig");

/// Top-level RAN L2 object.
pub const L2 = struct {
    lifecycle: lifecycle.Lifecycle = .{},
    l1_interface: l1_intf.L1Interface,
    l3_interface: l3_intf.L3Interface,
    sdap_instance: sdap.Sdap,
    pdcp_instance: pdcp.Pdcp,
    rlc_instance: rlc.Rlc,
    mac_instance: mac.Mac,
    scheduler_instance: scheduler.Scheduler,
    /// O5G `RAN_L2_FS_0_UL_HI_Task`: SDAP/PDCP uplink processing.
    ul_hi_worker: shared.thread.Worker,
    /// O5G `RAN_L2_FS_0_DL_HI_Task`: SDAP/PDCP downlink processing.
    dl_hi_worker: shared.thread.Worker,
    /// O5G `RAN_L2_FS_0_UL_LO_Task`: RLC/MAC uplink processing.
    ul_lo_worker: shared.thread.Worker,
    /// O5G `RAN_L2_FS_0_DL_LO_Task`: RLC/MAC downlink processing.
    dl_lo_worker: shared.thread.Worker,

    /// Initializes all L2 sublayers and task workers.
    pub fn init() lifecycle.Error!L2 {
        var self = L2{
            .l1_interface = try l1_intf.L1Interface.init(),
            .l3_interface = try l3_intf.L3Interface.init(),
            .sdap_instance = try sdap.Sdap.init(),
            .pdcp_instance = try pdcp.Pdcp.init(),
            .rlc_instance = try rlc.Rlc.init(),
            .mac_instance = try mac.Mac.init(),
            .scheduler_instance = try scheduler.Scheduler.init(),
            .ul_hi_worker = shared.thread.Worker.init("RAN_L2_FS_0_UL_HI_Task"),
            .dl_hi_worker = shared.thread.Worker.init("RAN_L2_FS_0_DL_HI_Task"),
            .ul_lo_worker = shared.thread.Worker.init("RAN_L2_FS_0_UL_LO_Task"),
            .dl_lo_worker = shared.thread.Worker.init("RAN_L2_FS_0_DL_LO_Task"),
        };
        try self.lifecycle.initialize();
        return self;
    }

    /// Stops L2 tasks and releases all L2 sublayers.
    pub fn deinit(self: *L2) void {
        self.dl_lo_worker.deinit();
        self.ul_lo_worker.deinit();
        self.dl_hi_worker.deinit();
        self.ul_hi_worker.deinit();
        self.scheduler_instance.deinit();
        self.mac_instance.deinit();
        self.rlc_instance.deinit();
        self.pdcp_instance.deinit();
        self.sdap_instance.deinit();
        self.l3_interface.deinit();
        self.l1_interface.deinit();
        self.lifecycle.deinitialize();
    }

    /// Starts all L2 sublayers and their task threads.
    pub fn start(self: *L2) lifecycle.Error!void {
        try self.lifecycle.start();
        errdefer self.lifecycle.stop() catch {};
        try self.l1_interface.start();
        errdefer self.l1_interface.stop() catch {};
        try self.l3_interface.start();
        errdefer self.l3_interface.stop() catch {};
        try self.sdap_instance.start();
        errdefer self.sdap_instance.stop() catch {};
        try self.pdcp_instance.start();
        errdefer self.pdcp_instance.stop() catch {};
        try self.rlc_instance.start();
        errdefer self.rlc_instance.stop() catch {};
        try self.mac_instance.start();
        errdefer self.mac_instance.stop() catch {};
        try self.scheduler_instance.start();
        errdefer self.scheduler_instance.stop() catch {};
        try self.ul_hi_worker.start();
        errdefer self.ul_hi_worker.stop();
        try self.dl_hi_worker.start();
        errdefer self.dl_hi_worker.stop();
        try self.ul_lo_worker.start();
        errdefer self.ul_lo_worker.stop();
        try self.dl_lo_worker.start();
    }

    /// Stops and joins all L2 task threads in reverse start order.
    pub fn stop(self: *L2) lifecycle.Error!void {
        self.dl_lo_worker.stop();
        self.ul_lo_worker.stop();
        self.dl_hi_worker.stop();
        self.ul_hi_worker.stop();
        try self.scheduler_instance.stop();
        try self.mac_instance.stop();
        try self.rlc_instance.stop();
        try self.pdcp_instance.stop();
        try self.sdap_instance.stop();
        try self.l3_interface.stop();
        try self.l1_interface.stop();
        try self.lifecycle.stop();
    }

    /// Returns true when L2 is running.
    pub fn isRunning(self: *const L2) bool {
        return self.lifecycle.isRunning();
    }
};
