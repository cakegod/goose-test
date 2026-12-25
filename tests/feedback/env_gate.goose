import testing from "../../testing";
// M17: one variable per layout, newline-separated roots and skip reasons
// naming the prerequisite.
fn test_sample_roots(t: Test&) {
    let roots = t.env_or_skip("GOOSE_TEST_SAMPLE_ROOTS", "sample external root checks", EnvFormat.Lines);
    var count = 0;
    for root in split(roots, 0) { if root.len > 0 { count++; } }
    t.equal(count, 2);
}
