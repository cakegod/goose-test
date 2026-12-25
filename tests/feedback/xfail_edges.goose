import testing;
// Explicit skip/pending and nested xfail keep their own outcome.
fn test_xf_skip(t: Test&) { t.xfail("known") { t.omit(Omit.Skip, "skip inside"); }; }
fn test_xf_pending(t: Test&) { t.xfail("known") { t.omit(Omit.Pending, "pending inside"); }; }
fn test_xf_row_skip(t: Test&) { t.named("r") { t.xfail("known") { t.omit(Omit.Skip, "skip inside"); }; }; }
fn test_xf_nested(t: Test&) { t.xfail("outer") { t.xfail("inner") { t.check(false); }; }; }
