const std = @import("std");
const Scanner = @import("wayland").Scanner;

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{});
    const optimize = b.standardOptimizeOption(.{});

    const scanner = Scanner.create(b, .{});

    scanner.addCustomProtocol(b.path("protocol/river-status-unstable-v1.xml"));

    scanner.generate("wl_output", 3);
    scanner.generate("zriver_status_manager_v1", 2);

    const wayland = b.createModule(.{ .root_source_file = scanner.result });

    const exe = b.addExecutable(.{
        .name = "rivertags",
        .root_module = b.createModule(.{
            .root_source_file = b.path("src/main.zig"),
            .target = target,
            .optimize = optimize,
        }),
    });

    exe.linkLibC();
    exe.root_module.addImport("wayland", wayland);
    exe.linkSystemLibrary("wayland-client");

    b.installArtifact(exe);

    const run = b.addRunArtifact(exe);
    run.step.dependOn(b.getInstallStep());
    if (b.args) |args| {
        run.addArgs(args);
    }

    const run_step = b.step("run", "Run rivertags");
    run_step.dependOn(&run.step);
}
