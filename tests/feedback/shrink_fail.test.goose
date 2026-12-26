import testing from "../../testing";
import shrink_helpers from "./helpers";
// M15: counterexamples include the deterministic seed and a minimal failing case.
fn int_range(t: Test&) { t.check_int(0, 20, Sample.Random { 8 }) { n => n % 2 == 0 }; }
fn int_pair(t: Test&) { t.check_int_pair(64, 0, 10, 0, 10) { a, b => !(a % 3 == 2 && b % 4 == 1) }; }
fn bytes(t: Test&) { t.check_bytes("abcd!xyz") { s => find(s, "!") < 0 }; }
fn custom_shrink(t: Test&) { t.check_shrink(9, 20, shrink_by_one) { n => n != 9 && n != 4 }; }
