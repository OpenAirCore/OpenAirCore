const std = @import("std");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{});
    const optimize = b.standardOptimizeOption(.{});

    const common_mod = b.addModule("common", .{
        .root_source_file = b.path("src/shared/mod.zig"),
        .target = target,
        .optimize = optimize,
    });

    const cn_mod = b.addModule("cn", .{
        .root_source_file = b.path("src/o_cn/cn.zig"),
        .target = target,
        .optimize = optimize,
        .imports = &.{
            .{ .name = "common", .module = common_mod },
        },
    });

    const ran_mod = b.addModule("ran", .{
        .root_source_file = b.path("src/o_ran/ran.zig"),
        .target = target,
        .optimize = optimize,
        .imports = &.{
            .{ .name = "common", .module = common_mod },
        },
    });

    const ue_mod = b.addModule("ue", .{
        .root_source_file = b.path("src/o_ue/ue.zig"),
        .target = target,
        .optimize = optimize,
        .imports = &.{
            .{ .name = "common", .module = common_mod },
        },
    });

    const apps = .{
        .{ "cn", "src/o_cn/app/main.zig", cn_mod },
        .{ "ran", "src/o_ran/app/main.zig", ran_mod },
        .{ "ue", "src/o_ue/app/main.zig", ue_mod },
    };

    const test_step = b.step("test", "Run tests");
    const tested_modules = .{ common_mod, cn_mod, ran_mod, ue_mod };
    inline for (tested_modules) |module| {
        const module_tests = b.addTest(.{
            .root_module = module,
        });
        const run_module_tests = b.addRunArtifact(module_tests);
        test_step.dependOn(&run_module_tests.step);
    }

    const csp_test_mod = b.createModule(.{
        .root_source_file = b.path("lib/csp/test.zig"),
        .target = target,
        .optimize = optimize,
    });
    const csp_tests = b.addTest(.{
        .root_module = csp_test_mod,
    });
    const run_csp_tests = b.addRunArtifact(csp_tests);
    test_step.dependOn(&run_csp_tests.step);

    inline for (apps) |app| {
        const app_module = b.createModule(.{
            .root_source_file = b.path(app[1]),
            .target = target,
            .optimize = optimize,
            .imports = &.{
                .{ .name = app[0], .module = app[2] },
            },
        });
        const exe = b.addExecutable(.{
            .name = app[0],
            .root_module = app_module,
        });
        b.installArtifact(exe);

        const run_step = b.step("run-" ++ app[0], "Run the " ++ app[0] ++ " app");
        const run_cmd = b.addRunArtifact(exe);
        run_cmd.step.dependOn(b.getInstallStep());
        run_cmd.addPassthruArgs();
        run_step.dependOn(&run_cmd.step);
    }
}
