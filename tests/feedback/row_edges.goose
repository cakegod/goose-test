import testing;
// Bare returns name only the current row, not earlier rows.
fn test_bare_second(t: Test&) {
    t.named("first") { t.check(true); };
    t.named("second") { return; };
}
fn test_bare_numeric(t: Test&) {
    t.each(2) { i => if i == 1 { return; } t.check(true); };
}
