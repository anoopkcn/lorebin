const std = @import("std");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{});
    const optimize = b.standardOptimizeOption(.{});
    const library = addLibrary(b, target, optimize, false);
    const exe = addLorebin(b, library, target, optimize, false);
    b.installArtifact(exe);

    const experiment = b.step("prototype", "Build both CLIs for the context comparison");
    const prototype = b.createModule(.{
        .root_source_file = b.path("prototype/main.zig"),
        .target = target,
        .optimize = optimize,
    });
    const sqlite = addSqlite(b, prototype, target, optimize);
    const helpers = b.createModule(.{
        .root_source_file = b.path("src/storage/sqlite.zig"),
        .target = target,
        .optimize = optimize,
    });
    helpers.addImport("sqlite", sqlite);
    prototype.addImport("db", helpers);
    const candidate = b.addExecutable(.{ .name = "lorebin-proto", .root_module = prototype });
    for ([_]*std.Build.Step.Compile{ exe, candidate }) |binary| {
        experiment.dependOn(&b.addInstallFileWithDir(binary.getEmittedBin(), .{ .custom = "prototype" }, binary.out_filename).step);
    }

    const run = b.addRunArtifact(exe);
    run.addPassthruArgs();
    b.step("run", "Run Lorebin").dependOn(&run.step);

    const tests = b.step("test", "Run unit and CLI tests");
    tests.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = library })).step);
    tests.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = exe.root_module })).step);
    const consumer = b.createModule(.{
        .root_source_file = b.path("tests/library.zig"),
        .target = target,
        .optimize = optimize,
    });
    consumer.addImport("lorebin", library);
    tests.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = consumer })).step);
    const architecture = b.addRunArtifact(b.addTest(.{ .root_module = b.createModule(.{
        .root_source_file = b.path("tests/architecture.zig"),
        .target = b.graph.host,
    }) }));
    architecture.setCwd(b.path("."));
    architecture.has_side_effects = true;
    tests.dependOn(&architecture.step);
    for ([_][]const u8{
        "tests/timeline.sh",
        "tests/temporal.sh",
        "tests/completion.sh",
        "tests/coordination.sh",
        "tests/storage.sh",
        "tests/lifecycle.sh",
        "tests/smoke.sh",
        "tests/cli.sh",
        "tests/history.sh",
        "tests/rules.sh",
        "tests/changes.sh",
        "tests/first-session.sh",
        "tests/memory.sh",
        "tests/graph.sh",
        "tests/context.sh",
        "tests/relations.sh",
        "tests/checks.sh",
        "tests/doctor.sh",
        "tests/upgrade.sh",
        "tests/skill.sh",
        "tests/suggestions.sh",
        "tests/agents.sh",
        "tests/retries.sh",
    }) |script| {
        const cli = b.addSystemCommand(&.{ "sh", script });
        cli.setName(script);
        cli.addArtifactArg(exe);
        tests.dependOn(&cli.step);
    }

    const release = b.step("release", "Pack Linux, macOS and Windows binaries in zig-out/releases");
    for ([_]std.Target.Query{
        .{ .cpu_arch = .x86_64, .os_tag = .linux, .abi = .musl },
        .{ .cpu_arch = .aarch64, .os_tag = .linux, .abi = .musl },
        .{ .cpu_arch = .x86_64, .os_tag = .macos },
        .{ .cpu_arch = .aarch64, .os_tag = .macos },
        .{ .cpu_arch = .x86_64, .os_tag = .windows, .abi = .gnu },
    }) |query| {
        const platform = b.resolveTargetQuery(query);
        const binary = addLorebin(b, addLibrary(b, platform, .ReleaseSafe, true), platform, .ReleaseSafe, true);
        const windows = platform.result.os.tag == .windows;
        const ext = if (windows) "zip" else "tar.gz";
        const platform_name = b.fmt("{t}-{t}", .{ platform.result.cpu.arch, platform.result.os.tag });
        const name = b.fmt("lorebin-{s}.{s}", .{ platform_name, ext });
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
        const package = b.step(b.fmt("release-{s}", .{platform_name}), b.fmt("Pack {s}", .{name}));
        package.dependOn(&b.addInstallFileWithDir(archive, .{ .custom = "releases" }, name).step);
        release.dependOn(package);
    }
    const verify = b.addSystemCommand(&.{ "sh", "tests/release.sh", "v" ++ @import("build.zig.zon").version, "--pack" });
    verify.addDirectoryArg(.{ .relative = .{ .base = .install_prefix, .sub_path = "releases" } });
    verify.step.dependOn(release);
    verify.step.dependOn(tests);
    b.step("check-release", "Test the build, package it and verify the installer").dependOn(&verify.step);
}

fn addLorebin(b: *std.Build, library: *std.Build.Module, target: std.Build.ResolvedTarget, optimize: std.builtin.OptimizeMode, strip: bool) *std.Build.Step.Compile {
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
    mod.addAnonymousImport("guide.md", .{ .root_source_file = b.path("skills/lorebin/guide.md") });
    mod.addImport("lorebin", library);
    return b.addExecutable(.{ .name = "lorebin", .root_module = mod });
}

fn addLibrary(b: *std.Build, target: std.Build.ResolvedTarget, optimize: std.builtin.OptimizeMode, release: bool) *std.Build.Module {
    const config: std.Build.Module.CreateOptions = .{
        .root_source_file = b.path("src/lorebin.zig"),
        .target = target,
        .optimize = optimize,
        .strip = if (release) true else null,
    };
    const mod = if (release) b.createModule(config) else b.addModule("lorebin", config);
    _ = addSqlite(b, mod, target, optimize);
    return mod;
}

fn addSqlite(b: *std.Build, mod: *std.Build.Module, target: std.Build.ResolvedTarget, optimize: std.builtin.OptimizeMode) *std.Build.Module {
    const sqlite = b.dependency("sqlite", .{});
    const bindings = b.addTranslateC(.{
        .root_source_file = sqlite.path("sqlite3.h"),
        .target = target,
        .optimize = optimize,
    }).createModule();
    mod.addImport("sqlite", bindings);
    mod.addCSourceFile(.{
        .file = sqlite.path("sqlite3.c"),
        .flags = &.{ "-DSQLITE_ENABLE_FTS5", "-DSQLITE_OMIT_LOAD_EXTENSION" },
    });
    return bindings;
}
