import testing;
// Bare returns name only the current row, not earlier rows.
fn bare_second(t: Test&) {
    t.it("first") { t.check(true); };
    t.it("second") { return; };
}
fn bare_numeric(t: Test&) {
    t.each(2) { i => if i == 1 { return; } t.check(true); };
}
