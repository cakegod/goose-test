import testing;

fn test_double(t: Test&) {
    t.each([[0, 0], [1, 2], [-3, -6]]) { row => t.equal(row[0] * 2, row[1]); };
}
// Check every row. Actual first, expected second, optional reason last.
// t.check(ok)  t.equal(ok, false)  t.check(false, "reason")
