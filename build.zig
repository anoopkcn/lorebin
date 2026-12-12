const std = @import("std");

/// Builds the CLI and tests for the selected target or packages all release targets.
pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{});
    const optimize = b.standardOptimizeOption(.{});
    const exe = addLorebin(b, target, optimize, null);
    b.installArtifact(exe);

    const run = b.addRunArtifact(exe);
    run.addPassthruArgs();
    b.step("run", "Run Lorebin").dependOn(&run.step);

    const tests = b.step("test", "Run unit and CLI tests");
    tests.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = exe.root_module })).step);
    for ([_][]const u8{ "tests/cli.sh", "tests/skill.sh" }) |script| {
        const cli = b.addSystemCommand(&.{ "sh", script });
        cli.addArtifactArg(exe);
        tests.dependOn(&cli.step);
    }

    const release = b.step("release", "Pack Linux and macOS binaries in zig-out/releases");
    for ([_]std.Target.Query{
        .{ .cpu_arch = .x86_64, .os_tag = .linux, .abi = .musl },
        .{ .cpu_arch = .aarch64, .os_tag = .linux, .abi = .musl },
        .{ .cpu_arch = .x86_64, .os_tag = .macos },
        .{ .cpu_arch = .aarch64, .os_tag = .macos },
    }) |query| {
        const platform = b.resolveTargetQuery(query);
        const binary = addLorebin(b, platform, .ReleaseSafe, true);
        const name = b.fmt("lorebin-{t}-{t}.tar.gz", .{ platform.result.cpu.arch, platform.result.os.tag });
        const tar = b.addSystemCommand(&.{ "tar", "-czf" });
        const archive = tar.addOutputFileArg(name);
        tar.addFileInput(b.path("LICENSE"));
        tar.addArgs(&.{ "LICENSE", "-C" });
        tar.addDirectoryArg(binary.getEmittedBinDirectory());
        tar.addArg("lorebin");
        release.dependOn(&b.addInstallFileWithDir(archive, .{ .custom = "releases" }, name).step);
    }
}

fn addLorebin(
    b: *std.Build,
    target: std.Build.ResolvedTarget,
    optimize: std.builtin.OptimizeMode,
    strip: ?bool,
) *std.Build.Step.Compile {
    const sqlite = b.dependency("sqlite", .{});
    const bindings = b.addTranslateC(.{
        .root_source_file = sqlite.path("sqlite3.h"),
        .target = target,
        .optimize = optimize,
    });
    const mod = b.createModule(.{
        .root_source_file = b.path("src/main.zig"),
        .target = target,
        .optimize = optimize,
        .strip = strip,
    });
    const options = b.addOptions();
    options.addOption([]const u8, "version", @import("build.zig.zon").version);
    mod.addOptions("options", options);
    mod.addAnonymousImport("skill.md", .{ .root_source_file = b.path("skills/lorebin/SKILL.md") });
    mod.addImport("sqlite", bindings.createModule());
    mod.addCSourceFile(.{
        .file = sqlite.path("sqlite3.c"),
        .flags = &.{ "-DSQLITE_ENABLE_FTS5", "-DSQLITE_OMIT_LOAD_EXTENSION" },
    });
    return b.addExecutable(.{ .name = "lorebin", .root_module = mod });
}
