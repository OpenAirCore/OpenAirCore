//! Component lifecycle management shared by all OpenAirCore subsystems.

const std = @import("std");

/// Errors returned when a lifecycle transition is invalid.
pub const Error = error{
    AlreadyInitialized,
    NotInitialized,
    AlreadyStarted,
    NotStarted,
    ThreadSpawnFailed,
};

/// Lifecycle state shared by CN, RAN, UE and their sub-components.
pub const State = enum {
    uninitialized,
    initialized,
    running,
    stopped,
};

/// Enforces a consistent `init -> start -> stop -> deinit` sequence.
///
/// A stopped component may be started again without being reinitialized.
pub const Lifecycle = struct {
    state: State = .uninitialized,

    /// Moves an uninitialized component to the initialized state.
    pub fn initialize(self: *Lifecycle) Error!void {
        if (self.state != .uninitialized) return error.AlreadyInitialized;
        self.state = .initialized;
    }

    /// Starts an initialized or previously stopped component.
    pub fn start(self: *Lifecycle) Error!void {
        switch (self.state) {
            .initialized, .stopped => self.state = .running,
            .uninitialized => return error.NotInitialized,
            .running => return error.AlreadyStarted,
        }
    }

    /// Stops a running component.
    pub fn stop(self: *Lifecycle) Error!void {
        if (self.state != .running) return error.NotStarted;
        self.state = .stopped;
    }

    /// Resets the component to the uninitialized state.
    pub fn deinitialize(self: *Lifecycle) void {
        self.state = .uninitialized;
    }

    /// Returns true when the component is currently running.
    pub fn isRunning(self: Lifecycle) bool {
        return self.state == .running;
    }
};

test "lifecycle follows init/start/stop/deinit transitions" {
    var lifecycle = Lifecycle{};
    try std.testing.expectEqual(State.uninitialized, lifecycle.state);

    try lifecycle.initialize();
    try std.testing.expectEqual(State.initialized, lifecycle.state);
    try std.testing.expectError(error.AlreadyInitialized, lifecycle.initialize());

    try lifecycle.start();
    try std.testing.expect(lifecycle.isRunning());
    try std.testing.expectError(error.AlreadyStarted, lifecycle.start());

    try lifecycle.stop();
    try std.testing.expectEqual(State.stopped, lifecycle.state);
    try std.testing.expectError(error.NotStarted, lifecycle.stop());

    // A stopped component can be restarted.
    try lifecycle.start();
    try lifecycle.stop();
    lifecycle.deinitialize();
    try std.testing.expectEqual(State.uninitialized, lifecycle.state);
    try std.testing.expectError(error.NotInitialized, lifecycle.start());
}
