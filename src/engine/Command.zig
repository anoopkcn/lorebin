const Record = @import("../model/Record.zig");
const Revision = Record.RecordRevision;
const Str = []const u8;

pub const default_lease: u32 = 900;

pub fn revision(bytes: ?Str) ?Revision {
    return Revision.init(bytes orelse return null);
}

pub const Target = struct { id: Str, revision: ?Revision = null };
pub const Change = struct {
    id: Str,
    revision: ?Revision = null,
    change: Record.Timeline.Change,
    context: []const Record.model.Condition = &.{},
};
pub const Update = struct { id: Str, revision: Revision, text: Str, verified: ?Str = null };
pub const Removal = struct { id: Str, revision: Revision, ref: ?Str = null, dry_run: bool = false };
pub const Feedback = struct { id: Str, revision: ?Revision = null, message: Str };
pub const Renew = struct { id: Str, revision: ?Revision = null, lease: u32 = default_lease };
pub const Report = struct { id: Str, revision: ?Revision = null, text: Str, passed: ?bool = null };
pub const Finish = struct {
    id: Str,
    revision: ?Revision = null,
    message: ?Str = null,
    commit: ?Str = null,
    verified: ?Str = null,
    conditions: ?Record.SectionText = null,
};
pub const Claim = struct {
    id: ?Str = null,
    lease: u32 = default_lease,
    review: bool = false,
    tag: ?Str = null,
    file: ?Str = null,
    descending: bool = false,
    updated: bool = false,
    all: bool = false,
    mine: bool = false,
    blocked: bool = false,
    needs_me: bool = false,

    pub fn pollFilters(c: Claim) Tasks {
        return .{
            .ready = true,
            .limit = 1,
            .tag = c.tag,
            .file = c.file,
            .descending = c.descending,
            .updated = c.updated,
            .all = c.all,
            .mine = c.mine,
            .blocked = c.blocked,
            .needs_me = c.needs_me,
        };
    }
};

pub const Tasks = struct {
    id: ?Str = null,
    ready: bool = false,
    blocked: bool = false,
    needs_me: bool = false,
    mine: bool = false,
    all: bool = false,
    compact: bool = false,
    tag: ?Str = null,
    file: ?Str = null,
    descending: bool = false,
    updated: bool = false,
    limit: ?usize = null,
};

pub const Overview = struct {
    all: bool = false,
    needs_me: bool = false,
    kind: ?Record.Kind = null,
    tag: ?Str = null,
    file: ?Str = null,
    descending: bool = false,
    updated: bool = false,
    limit: ?usize = null,
    context: []const Record.model.Condition = &.{},
};

pub const Suggestions = struct {
    id: ?Str = null,
    all: bool = false,
    box: ?Record.model.SuggestionState.Box = null,
    kind: ?Record.Kind = null,
    tag: ?Str = null,
    file: ?Str = null,
    status: ?Str = null,
    descending: bool = false,
    limit: ?usize = null,
    compact: bool = false,
};
pub const History = struct { id: Str, revision: ?Revision = null, compact: bool = false };
pub const Query = union(enum) {
    timeline: struct { id: Str },
    inspect: struct { id: Str },
    history: History,
    overview: Overview,
    list: Tasks,
    status: Tasks,
    suggestions: Suggestions,
    events: struct { id: Str },
    policy,
};

pub const Comment = struct { id: Str, message: Str, section: ?Str = null };
pub const Reason = struct { id: Str, message: ?Str = null };
pub const Mutation = union(enum) {
    create: struct { text: Str },
    update: Update,
    reopen: Target,
    remove: Removal,
    change_action: Change,
    claim: Claim,
    renew: Renew,
    release: Reason,
    report: Report,
    finish: Finish,
    accept_work: Target,
    request_changes: Feedback,
    suggest: struct { text: Str },
    accept: struct { id: Str, kind: ?Record.Kind = null },
    dismiss: Reason,
    withdraw: Reason,
    review: Comment,
    request: Comment,
    reply: Comment,
};

pub const Route = struct { project: ?Str = null, generation: ?Str = null, key: ?Str = null };

pub const Action = union(enum) {
    query: Query,
    mutation: Mutation,
    process: bool,
};
