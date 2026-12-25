import testing from "../../testing";
// m4: t.done_row() is an approved early exit; a bare return
// still fails with the row label in the diagnostic.
fn test_early(t: Test&) {
    t.named("has space") { t.is_true(true); t.done_row(); t.fail("unreachable"); };
}
fn test_bare(t: Test&) {
    t.named("early exit") { return; };
}
fn test_nested(t: Test&) {
    t.named("context") {
        t.context("x", 1) { t.is_true(true); t.done_row(); };
        t.fail("unreachable");
    };
}
