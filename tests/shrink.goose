import testing from "../testing";
fn test_range(t: Test&) {
    t.check_int_monotone(100, 0, 99999) { n => n < 17 };
}
