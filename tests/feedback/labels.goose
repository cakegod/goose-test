import testing from "../../testing";
// M8, m1: display labels with spaces, auto-suffixed duplicates, multiple
// cases tables and row listing/selection.
fn test_labels(t: Test&) {
    t.named("Ice Nova") { t.check(true); };
    t.named("dup") { t.check(true); };
    t.named("dup") { t.check(true); };
    t.each(2) { i => t.equal(i, i); };
    t.each(2) { i => t.check(i >= 0 && i <= 1); };
}
