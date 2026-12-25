import testing from "../../testing";
fn test_mixed(t: Test&) {
    t.named("1") { t.is_true(true); };
    t.cases(1) { i => t.equal(i, 0); };
    t.named_id("1a", "same") { t.is_true(true); };
    t.named("same") { t.is_true(true); };
    t.named("same") { t.is_true(true); };
}
