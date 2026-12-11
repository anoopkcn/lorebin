const std = @import("std");

/// Builds the CLI and its tests for the selected target.
pub fn build(b: *std.Build) void {
    const mod = b.createModule(.{
        .root_source_file = b.path("src/main.zig"),
        .target = b.standardTargetOptions(.{}),
        .optimize = b.standardOptimizeOption(.{}),
    });
    const exe = b.addExecutable(.{ .name = "lorebin", .root_module = mod });
    b.installArtifact(exe);

    const run = b.addRunArtifact(exe);
    run.addPassthruArgs();
    b.step("run", "Run Lorebin").dependOn(&run.step);

    const tests = b.step("test", "Run unit and CLI tests");
    tests.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = mod })).step);
    const cli = b.addSystemCommand(&.{ "sh", "tests/cli.sh" });
    cli.addArtifactArg(exe);
    tests.dependOn(&cli.step);
}
