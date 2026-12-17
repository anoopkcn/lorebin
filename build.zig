const std = @import("std");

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
    for ([_][]const u8{ "tests/cli.sh", "tests/skill.sh", "tests/history.sh", "tests/decisions.sh", "tests/changes.sh", "tests/first-session.sh", "tests/memory.sh", "tests/graph.sh" }) |script| {
        const cli = b.addSystemCommand(&.{ "sh", script });
        cli.addArtifactArg(exe);
        tests.dependOn(&cli.step);
    }

    const ranking = b.addSystemCommand(&.{ "sh", "tests/ranking.sh" });
    ranking.addArtifactArg(exe);
    b.step("ranking", "Measure search ranking on fixed queries").dependOn(&ranking.step);

    const release = b.step("release", "Pack Linux, macOS and Windows binaries in zig-out/releases");
    for ([_]std.Target.Query{
        .{ .cpu_arch = .x86_64, .os_tag = .linux, .abi = .musl },
        .{ .cpu_arch = .aarch64, .os_tag = .linux, .abi = .musl },
        .{ .cpu_arch = .x86_64, .os_tag = .macos },
        .{ .cpu_arch = .aarch64, .os_tag = .macos },
        .{ .cpu_arch = .x86_64, .os_tag = .windows, .abi = .gnu },
    }) |query| {
        const platform = b.resolveTargetQuery(query);
        const binary = addLorebin(b, platform, .ReleaseSafe, true);
        const windows = platform.result.os.tag == .windows;
        const ext = if (windows) "zip" else "tar.gz";
        const name = b.fmt("lorebin-{t}-{t}.{s}", .{ platform.result.cpu.arch, platform.result.os.tag, ext });
        const pack = if (windows) b.addSystemCommand(&.{ "zip", "-qj" }) else b.addSystemCommand(&.{ "tar", "--format=ustar", "-czf" });
        const archive = pack.addOutputFileArg(name);
        pack.addFileInput(b.path("LICENSE"));
        pack.addArg("LICENSE");
        if (windows) {
            pack.addFileArg(binary.getEmittedBin());
        } else {
            pack.addArg("-C");
            pack.addDirectoryArg(binary.getEmittedBinDirectory());
            pack.addArg("lorebin");
        }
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
    inline for (@import("src/skill.zig").topics) |topic| {
        mod.addAnonymousImport(topic ++ ".md", .{ .root_source_file = b.path("skills/lorebin/references/" ++ topic ++ ".md") });
    }
    mod.addAnonymousImport("stub-v0.md", .{ .root_source_file = b.path("skills/stubs/v0.md") });
    mod.addAnonymousImport("stub-v1.md", .{ .root_source_file = b.path("skills/stubs/v1.md") });
    mod.addAnonymousImport("stub-v2.md", .{ .root_source_file = b.path("skills/stubs/v2.md") });
    mod.addImport("sqlite", bindings.createModule());
    mod.addCSourceFile(.{
        .file = sqlite.path("sqlite3.c"),
        .flags = &.{ "-DSQLITE_ENABLE_FTS5", "-DSQLITE_OMIT_LOAD_EXTENSION" },
    });
    return b.addExecutable(.{ .name = "lorebin", .root_module = mod });
}
