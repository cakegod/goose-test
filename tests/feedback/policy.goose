import testing from "../../testing";
fn test_pass(t: Test&) { t.check(true); }
fn test_pending(t: Test&) { t.omit(Omit.Pending, "function"); }
fn test_expected(t: Test&) { t.xfail("known") { t.check(false); }; }
fn test_rows(t: Test&) {
    t.named("pending") { t.omit(Omit.Pending, "named"); };
    t.each(1) { i => t.omit(Omit.Pending, "numeric"); };
}
fn test_generated(t: Test&) { t.generated(1) { i, _ => t.omit(Omit.Pending, "generated"); }; }
