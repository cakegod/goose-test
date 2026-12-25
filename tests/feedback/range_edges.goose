import testing from "../../testing";
fn test_full_pair(t: Test&) {
    t.property_int_pair(4, -9223372036854775807 - 1, 9223372036854775807, -9223372036854775807 - 1, 9223372036854775807) { a, b => t.is_true(true); };
}
fn test_full_range(t: Test&) {
    t.check_int_range(4, -9223372036854775807 - 1, 9223372036854775807) { n => n >= -9223372036854775807 - 1 && n <= 9223372036854775807 };
}
fn test_full_pair_check(t: Test&) {
    t.check_int_pair(4, -9223372036854775807 - 1, 9223372036854775807, -9223372036854775807 - 1, 9223372036854775807) { a, b => a == a && b == b };
}
fn test_boundary_full(t: Test&) {
    t.check_int_boundaries(-9223372036854775807 - 1, 9223372036854775807) { n => n >= -9223372036854775807 - 1 && n <= 9223372036854775807 };
}
fn test_boundary_single_max(t: Test&) {
    t.check_int_boundaries(9223372036854775807, 9223372036854775807) { n => n == 9223372036854775807 };
}
