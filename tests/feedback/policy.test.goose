import testing from "../../testing";
fn pass(t: Test&) { t.check(true); }
fn pending(t: Test&) { t.omit(Omit.Pending, "function"); }
fn expected(t: Test&) { t.xfail("known") { t.check(false); }; }
fn rows(t: Test&) {
    t.it("pending") { t.omit(Omit.Pending, "named"); };
    t.each(1) { i => t.omit(Omit.Pending, "numeric"); };
}
fn generated(t: Test&) { t.each(1, true) { i, _ => t.omit(Omit.Pending, "generated"); }; }
