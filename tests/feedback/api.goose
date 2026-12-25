import testing from "../../testing";
import process from "../../process";
import dictionary;
fn fixtures<T>(t: T&) {
    let root = t.temp_dir("", Scratch.Fresh);
    let path = t.fixture("value", "data", Scratch.At { root });
    t.check(is_dir(root));
    t.check(file_exists(path));
    let _, out, err = t.command(["/bin/true"]);
    t.equal(out.len, 0);
    let _, value, _ = t.command(["/bin/echo", "ok"], ProcessOptions {}, Exit.Code { 0 }, "echo");
    t.equal(value, "ok\n");
}
fn test_helpers(t: Test&) { fixtures(t); }
fn test_optional(t: Test&) {
    var values: dictionary<i64, i64> = dictionary<i64, i64> {};
    values.insert(1, 0);
    t.equal(!values.get(1), false);
    t.check(!values.get(2));
    let value = t.require_some(values.get(1));
    t.equal(value, 0);
}
fn test_collections(t: Test&) {
    t.check(true);
    t.equal(false, false);
    t.is_sorted([1, 2, 2]);
    t.is_unique([1, 2, 3]);
    t.items_equal([1, 2, 1], [1, 1, 2], Items.Multiset);
}
