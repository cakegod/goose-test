import testing from "../testing";
import os;
fn test_retry(t: Test&) {
    var flag: u8[>..] = [];
    t.is_false(env("GT_REPRODUCE", flag), "expected for history check");
}
fn test_other(t: Test&) { t.is_true(true); }
