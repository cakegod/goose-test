import testing from "../testing";
fn test_named_return(t: Test&) {
    t.expect_cases(2);
    t.named("first") { t.is_true(true); return; };
    t.named("second") { t.is_true(true); };
}
fn test_generated_return(t: Test&) {
    t.generated(3) { i => t.is_true(true); if i == 1 { return; } };
}
fn test_context_return(t: Test&) {
    t.context("input", 42) { t.is_true(true); return; };
    t.is_true(true);
}
fn test_nested_context_return(t: Test&) {
    t.named("row") { t.context("input", 1) { t.is_true(true); return; }; };
}
fn test_legit_pass(t: Test&) {
    t.named("pass") { t.context("input", 1) { t.is_true(true); }; };
    t.is_true(true);
    return;
}
fn test_legit_fail(t: Test&) {
    t.named("skip") { t.context("input", 2) { t.skip("skip row"); }; };
    t.named("fail") { t.context("input", 3) { t.fail("row failure"); }; };
}
