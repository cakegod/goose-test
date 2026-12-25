import testing from "../../testing";
// M3: every assertion names test, file, line, expected, actual and reason.
fn test_is_true(t: Test&) { t.equal(false, true, "reason one"); }
fn test_prefix(t: Test&) { t.compare("item", "gem", "prefix reason") { a, b => starts_with(a, b) }; }
fn test_row(t: Test&) { t.named("has space") { t.equal(1, 2, "eq reason"); }; }
fn test_approx_equal(t: Test&) { t.approx_equal(1.0, 2.0, 0.1, "tol reason"); }
fn test_contains(t: Test&) { t.compare("abc", "zz", "needle reason") { a, b => find(a, b) >= 0 }; }
