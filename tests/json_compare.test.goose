import testing from "../testing";
fn reordered(t: Test&) {
    t.json_equal("{\"a\":[1,2],\"b\":{\"c\":true}}", "{\"b\":{\"c\":true},\"a\":[1,2]}");
}
fn escaped(t: Test&) {
    t.json_equal("\"abc\"", "\"a\\u0062c\"");
    t.json_equal("{\"a\\u0062c\":1}", "{\"abc\":1}");
}
fn large_equal(t: Test&) {
    t.json_equal("9223372036854775808", "9223372036854775808");
    t.json_equal("[-0,1.25,1e0]", "[-0, 1.25, 1e0]");
}
fn large_diff(t: Test&) { t.json_equal("9223372036854775808", "9223372036854775809"); }
fn adjacent(t: Test&) { t.json_equal("[1.0000000000000001]", "[1.0000000000000002]"); }
fn int_float(t: Test&) { t.json_equal("1", "1.0"); }
fn float_exp(t: Test&) { t.json_equal("1.0", "1e0"); }
fn negative_zero(t: Test&) { t.json_equal("-0", "0"); }
fn string_number(t: Test&) { t.json_equal("\"1\"", "1"); }
fn invalid(t: Test&) { t.json_equal("{", "{}"); }
fn duplicate(t: Test&) { t.json_equal("{\"x\":1,\"x\":1}", "{\"x\":1,\"x\":1}"); }
fn invalid_number(t: Test&) { t.json_equal("01", "01"); }
fn numeric_key(t: Test&) { t.json_equal("{ 1 : 2}", "{ 1 : 2}"); }
fn exponent_case(t: Test&) { t.json_equal("1e+2", "1E2"); }
