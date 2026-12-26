import testing from "../testing";
fn named_return(t: Test&) {
    t.count(Count.Cases, 2);
    t.it("first") { t.check(true); return; };
    t.it("second") { t.check(true); };
}
fn generated_return(t: Test&) {
    t.each(3, true) { i, _ => t.check(true); if i == 1 { return; } };
}
fn nested_it(t: Test&) {
    t.it("outer") { t.it("inner") { t.check(true); }; };
}
fn legit_pass(t: Test&) {
    t.it("pass") { t.check(true); };
    t.check(true);
    return;
}
fn legit_fail(t: Test&) {
    t.it("skip") { t.omit(Omit.Skip, "skip row"); };
    t.it("fail") { t.check(false, "row failure"); };
}
