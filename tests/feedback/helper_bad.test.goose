import testing from "../../testing";
fn helper(x: i64) -> i64 { return x; }
fn ok(t: Test&) { t.equal(helper(1), 1); }
