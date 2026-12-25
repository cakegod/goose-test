import testing from "../../testing";
// M1: suite argv after -- reach t.raw_args().
fn test_suite_args(t: Test&) {
    let rest = t.raw_args();
    t.equal(rest.len, 2);
    t.equal(rest[0], "alpha");
    t.equal(rest[1], "beta gamma");
}
