import testing from "../../../testing";
fn helper<T>(t: T&) { t.check(true); }
struct Other {}
fn check(x: Other&) {}
fn unrelated(t: Test&, x: Other&) { x.check(); }
