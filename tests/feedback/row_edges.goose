import testing;
// Bare returns name only the current row, not earlier rows.
fn test_bare_second(t: Test&) {
    t.named("first") { t.is_true(true); };
    t.named("second") { return; };
}
fn test_bare_numeric(t: Test&) {
    t.cases(2) { i => if i == 1 { return; } t.is_true(true); };
}
