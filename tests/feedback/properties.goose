import testing from "../../testing";
// M15: deterministic property, generator, boundary, pair, string, byte and custom shrink helpers.
fn shrink_toward_zero(n: i64) -> i64, bool {
    if n <= 0 { return 0, false; }
    return n - 1, true;
}
fn test_property(t: Test&) {
    t.generated(5) { _, r => let n = rand_u64(r); t.equal((n >> 1) << 1, n & ~(1 as u64)); };
}
fn test_property_int_pair(t: Test&) {
    t.property_int_pair(5, 0, 10, 0, 10) { a, b => t.check(a >= 0 && a <= 10 && b >= 0 && b <= 10); };
}
fn test_property_bytes(t: Test&) {
    t.property_bytes(4, "ab\n", 3) { s => t.check(s.len <= 3); };
}
fn test_check_int_boundaries(t: Test&) {
    t.check_int(-2, 3) { n => n >= -2 && n <= 3 };
}
fn test_check_int_range(t: Test&) {
    t.check_int(0, 20, Sample.Random { 5 }) { n => n >= 0 && n <= 20 };
}
fn test_check_int_pair(t: Test&) {
    t.check_int_pair(5, 0, 5, 0, 5) { a, b => a >= 0 && b >= 0 };
}
fn test_check_shrink(t: Test&) {
    t.check_shrink(5, 10, shrink_toward_zero) { n => n >= 0 };
}
fn test_check_bytes(t: Test&) {
    t.check_bytes("abc") { s => find(s, "!") < 0 };
}
