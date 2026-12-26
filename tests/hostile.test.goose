import testing from "../testing";
import std;
import os;
fn exit(t: Test&) { exit(0); }
fn spin(t: Test&) { while clock_ns() > 0 {} }
fn bytes(t: Test&) { t.check(false, "bad:\xe2\x82\xff\0\x1b<&\""); }
fn is_empty(t: Test&) {}
fn healthy(t: Test&) { t.equal(4, 4); }
fn binary(t: Test&) { t.bytes_equal("x\nÅ\xff", "x\nÅ\xbb"); }
fn count(t: Test&) { t.count(Count.Assertions, 2); t.check(true); }
fn case_count(t: Test&) { t.count(Count.Cases, 2); t.each(1) { i => t.equal(i, 0); }; }
fn json(t: Test&) { t.json_equal("[1,2]", "[2,1]"); }
fn duplicate_json(t: Test&) { t.json_equal("{\"x\":1,\"x\":1}", "{\"x\":1,\"x\":1}"); }
fn bytes_context(t: Test&) {
    t.check_bytes("a!bcd") { data => find(data, "!") < 0 };
}
