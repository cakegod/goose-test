import testing from "../../testing";
// M8, m1: display labels with spaces, auto-suffixed duplicates, multiple
// cases tables and row listing/selection.
fn test_labels(t: Test&) {
    t.named("Ice Nova") { t.is_true(true); };
    t.named("dup") { t.is_true(true); };
    t.named("dup") { t.is_true(true); };
    t.cases(2) { i => t.equal(i, i); };
    t.cases(2) { i => t.is_in_range(i, 0, 1); };
}
