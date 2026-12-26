import testing;
// Skipped and pending rows do not fail an assertion expectation.
fn assert_skip(t: Test&) {
    t.count(Count.Assertions, 2);
    t.it("pass") { t.check(true); };
    t.it("skip") { t.omit(Omit.Skip, "not here"); };
}
fn assert_pending(t: Test&) {
    t.count(Count.Assertions, 2);
    t.it("pass") { t.check(true); };
    t.it("later") { t.omit(Omit.Pending, "later"); };
}
