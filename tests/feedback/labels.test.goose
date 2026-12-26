import testing from "../../testing";
// M8, m1: labels with spaces, unique labels, multiple tables and row selection.
fn labels(t: Test&) {
    t.it("Ice Nova") { t.check(true); };
    t.it("dup") { t.check(true); };
    t.it("dup_again") { t.check(true); };
    t.each(2) { i => t.equal(i, i); };
    t.each(2) { i => t.check(i >= 0 && i <= 1); };
}
