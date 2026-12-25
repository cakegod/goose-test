import testing;
// Skipped and pending rows do not fail an assertion expectation.
fn test_assert_skip(t: Test&) {
    t.count(Count.Assertions, 2);
    t.named("pass") { t.check(true); };
    t.named("skip") { t.omit(Omit.Skip, "not here"); };
}
fn test_assert_pending(t: Test&) {
    t.count(Count.Assertions, 2);
    t.named("pass") { t.check(true); };
    t.named("later") { t.omit(Omit.Pending, "later"); };
}
