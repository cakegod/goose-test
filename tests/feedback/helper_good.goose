import testing from "../../testing";
fn helper<T>(t: T&) { t.check(true); }
fn test_ok(t: Test&) { helper(t); }
struct Other {}
fn check(x: Other&) {}
fn unrelated(t: Test&, x: Other&) { x.check(); }
