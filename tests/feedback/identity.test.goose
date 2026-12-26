import testing from "../../testing";
fn mixed(t: Test&) {
    t.each(1) { i => t.equal(i, 0); };
    t.it("same_one") { t.check(true); };
    t.it("same_two") { t.check(true); };
    t.it("more") { t.check(true); };
}
