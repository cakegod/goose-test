import testing from "../../testing";
// M2: t.check(false, reason) records one assertion and --strict accepts a fail-only test.
fn test_fail_only(t: Test&) {
    t.count(Count.Assertions, 1);
    t.check(false, "explicit failure");
}
