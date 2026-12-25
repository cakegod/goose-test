import testing from "../../testing";
fn helper<T>(t: T&) { t.is_true(true); }
fn test_ok(t: Test&) { helper(t); }
struct Other {}
fn is_true(x: Other&) {}
fn unrelated(t: Test&, x: Other&) { x.is_true(); }
