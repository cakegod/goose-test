import testing from "../../testing";
fn test_mixed(t: Test&) {
    t.named("1") { t.check(true); };
    t.each(1) { i => t.equal(i, 0); };
    t.named("same", Key.Id { "1a" }) { t.check(true); };
    t.named("same") { t.check(true); };
    t.named("same") { t.check(true); };
}
