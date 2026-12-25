import testing from "../testing";
fn test_named_return(t: Test&) {
    t.count(Count.Cases, 2);
    t.named("first") { t.check(true); return; };
    t.named("second") { t.check(true); };
}
fn test_generated_return(t: Test&) {
    t.generated(3) { i, _ => t.check(true); if i == 1 { return; } };
}
fn test_context_return(t: Test&) {
    t.context("input", 42) { t.check(true); return; };
    t.check(true);
}
fn test_nested_context_return(t: Test&) {
    t.named("row") { t.context("input", 1) { t.check(true); return; }; };
}
fn test_legit_pass(t: Test&) {
    t.named("pass") { t.context("input", 1) { t.check(true); }; };
    t.check(true);
    return;
}
fn test_legit_fail(t: Test&) {
    t.named("skip") { t.context("input", 2) { t.omit(Omit.Skip, "skip row"); }; };
    t.named("fail") { t.context("input", 3) { t.check(false, "row failure"); }; };
}
