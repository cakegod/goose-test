import testing;
// Explicit skip/pending and nested xfail keep their own outcome.
fn xf_skip(t: Test&) { t.xfail("known") { t.omit(Omit.Skip, "skip inside"); }; }
fn xf_pending(t: Test&) { t.xfail("known") { t.omit(Omit.Pending, "pending inside"); }; }
fn xf_row_skip(t: Test&) { t.it("r") { t.xfail("known") { t.omit(Omit.Skip, "skip inside"); }; }; }
fn xf_nested(t: Test&) { t.xfail("outer") { t.xfail("inner") { t.check(false); }; }; }
