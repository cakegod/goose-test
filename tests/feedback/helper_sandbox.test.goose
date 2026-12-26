import testing from "../../testing";
fn root(x: i64) -> i64 { return x; }
fn bad(t: Test&) { t.equal(root(1), 1); }
