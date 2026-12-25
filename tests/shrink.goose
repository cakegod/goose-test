import testing from "../testing";
fn test_range(t: Test&) {
    t.check_int(0, 99999, Sample.Monotone { 100 }) { n => n < 17 };
}
