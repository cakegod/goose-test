import testing;
// Skipped and pending rows do not fail an assertion expectation.
fn test_assert_skip(t: Test&) {
    t.expect_assertions(2);
    t.named("pass") { t.is_true(true); };
    t.named("skip") { t.skip("not here"); };
}
fn test_assert_pending(t: Test&) {
    t.expect_assertions(2);
    t.named("pass") { t.is_true(true); };
    t.named("later") { t.pending("later"); };
}
