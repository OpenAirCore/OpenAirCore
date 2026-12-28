//! Reusable lifecycle-aware component helper.

const std = @import("std");

const lifecycle = @import("lifecycle.zig");

/// Creates a small component type with a compile-time name and standard
/// `init`/`start`/`stop`/`deinit` lifecycle methods.
pub fn Component(comptime component_name: []const u8) type {
    return struct {
        pub const name = component_name;

        lifecycle: lifecycle.Lifecycle = .{},

        /// Initializes the component.
        pub fn init() lifecycle.Error!@This() {
            var self = @This(){};
            try self.lifecycle.initialize();
            return self;
        }

        /// Resets the component to the uninitialized state.
        pub fn deinit(self: *@This()) void {
            self.lifecycle.deinitialize();
        }

        /// Starts the component.
        pub fn start(self: *@This()) lifecycle.Error!void {
            try self.lifecycle.start();
        }

        /// Stops the component.
        pub fn stop(self: *@This()) lifecycle.Error!void {
            try self.lifecycle.stop();
        }

        /// Returns true when the component is running.
        pub fn isRunning(self: *const @This()) bool {
            return self.lifecycle.isRunning();
        }
    };
}

test "component helper enforces lifecycle" {
    const Dummy = Component("Dummy");
    var dummy = try Dummy.init();
    defer dummy.deinit();
    try std.testing.expectEqualStrings("Dummy", Dummy.name);
    try dummy.start();
    try std.testing.expect(dummy.isRunning());
    try dummy.stop();
    try std.testing.expect(!dummy.isRunning());
}
