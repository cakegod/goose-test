import testing from "../testing";
import std;
fn matrix(t: Test&) {
    for label in ["first", "middle", "last"] {
        t.it(label) { t.equal(label, "middle"); };
    }
}
fn indices(t: Test&) {
    t.each(3) { i => t.equal(i, 1); };
}
