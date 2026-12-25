pub const Record = @import("model/Record.zig");
pub const Memory = Record.Memory;
pub const Relation = @import("model/Relation.zig").Relation;
pub const Timeline = Record.Timeline;
pub const Workflow = @import("model/Workflow.zig");
pub const Check = @import("model/Check.zig");
pub const RecordRevision = Record.RecordRevision;
pub const StatementId = Record.StatementId;

pub const Queue = @import("Queue.zig");
pub const Principal = Eligibility.Principal;
pub const Role = Eligibility.Role;
pub const Attempt = Eligibility.Attempt;
pub const commands = @import("engine/Command.zig");
pub const Command = commands.Mutation;
pub const Query = commands.Query;
pub const protocol = @import("protocol/Host.zig");
pub const Reply = @import("protocol/Reply.zig");
pub const Overview = @import("Overview.zig");
pub const Eligibility = @import("engine/Eligibility.zig");
pub const Resolution = @import("engine/Resolution.zig");
pub const Evidence = @import("engine/Evidence.zig");

pub const Project = storage.Project;
pub const storage = struct {
    pub const upgrade018 = @import("storage/upgrade.zig").run;
    pub const assessments = @import("storage/Decisions.zig").assessments;
    pub const Project = @import("storage/Project.zig");
    pub const State = @import("storage/State.zig");
    pub const Registry = @import("storage/Registry.zig");
    pub const Catalog = @import("storage/Catalog.zig");
    pub const Doctor = @import("storage/Doctor.zig");
    pub const Policy = @import("storage/Policy.zig");
    pub const Drafts = @import("storage/Drafts.zig");
    pub const Suggestion = @import("storage/Suggestion.zig");
    pub const ShortIds = @import("storage/ShortIds.zig");
    pub const evidence = @import("storage/evidence.zig");
    pub const verification = @import("storage/verification.zig");
};

pub const search = struct {
    pub const Index = @import("search/Index.zig");
    pub const ContextQuery = @import("search/ContextQuery.zig");
    pub const attention = @import("search/attention.zig");
    pub const connected_recall = @import("search/connected_recall.zig");
    pub const diff = @import("search/diff.zig");
    pub const graph = @import("search/graph.zig");
    pub const history = @import("search/history.zig");
    pub const linked = @import("search/linked.zig");
    pub const measurements = @import("search/measurements.zig");
    pub const query = @import("search/query.zig");
    pub const recall = @import("search/recall.zig");
    pub const retrieval = @import("search/retrieval.zig");
    pub const review = @import("search/review.zig");
    pub const similar = @import("search/similar.zig");
    pub const source = @import("search/source.zig");
    pub const spelling = @import("search/spelling.zig");
    pub const sync = @import("search/sync.zig");
};

pub const http = @import("interfaces/http/share.zig");
pub const testing = struct {
    pub const TestProject = @import("testing/TestProject.zig");
};

test {
    _ = Record;
    _ = Workflow;
    _ = Queue;
    _ = Overview;
    _ = Eligibility;
    _ = Resolution;
    _ = Evidence;
    _ = storage.Drafts;
    _ = storage.Policy;
    _ = storage.Project;
    _ = storage.Registry;
    _ = storage.Catalog;
    _ = storage.verification;
    _ = storage.evidence;
    _ = search.Index;
    _ = search.graph;
    _ = search.history;
    _ = search.retrieval;
    _ = search.review;
    _ = search.source;
    _ = search.spelling;
    _ = @import("storage/remove.zig");
    _ = @import("engine/Decision.zig");
    _ = protocol;
    _ = commands;
}
