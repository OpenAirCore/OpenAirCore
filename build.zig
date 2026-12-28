const std = @import("std");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{});
    const optimize = b.standardOptimizeOption(.{});

    const apps = .{
        .{ "cn", "src/cn/app/main.zig" },
        .{ "ran", "src/ran/app/main.zig" },
        .{ "ue", "src/ue/app/main.zig" },
    };

    const test_step = b.step("test", "Run tests");

    inline for (apps) |app| {
        const exe = b.addExecutable(.{
            .name = app[0],
            .root_module = b.createModule(.{
                .root_source_file = b.path(app[1]),
                .target = target,
                .optimize = optimize,
            }),
        });
        b.installArtifact(exe);

        const run_step = b.step("run-" ++ app[0], "Run the " ++ app[0] ++ " app");
        const run_cmd = b.addRunArtifact(exe);
        run_cmd.step.dependOn(b.getInstallStep());
        run_cmd.addPassthruArgs();
        run_step.dependOn(&run_cmd.step);

        const exe_tests = b.addTest(.{
            .root_module = exe.root_module,
        });
        const run_exe_tests = b.addRunArtifact(exe_tests);
        test_step.dependOn(&run_exe_tests.step);
    }
}
