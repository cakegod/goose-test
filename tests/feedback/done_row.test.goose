import testing from "../../testing";
// m4: t.done_row() is an approved early exit; a bare return
// still fails with the row label in the diagnostic.
fn early(t: Test&) {
    t.it("has space") { t.check(true); t.done_row(); t.check(false, "unreachable"); };
}
fn bare(t: Test&) {
    t.it("early exit") { return; };
}
fn nested(t: Test&) {
    t.it("context") {
        t.check(true); t.done_row();
        t.check(false, "unreachable");
    };
}
