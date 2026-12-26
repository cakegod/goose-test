import testing from "../testing";
fn range(t: Test&) {
    t.check_int(0, 99999, Sample.Monotone { 100 }) { n => n < 17 };
}
