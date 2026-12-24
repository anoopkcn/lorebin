const application = @import("interfaces/cli/application.zig");

pub const main = application.main;
pub const lorebin_diagnostics = @import("interfaces/cli/terminal.zig");

test {
    _ = application;
}
