import testing from "../../testing";
import dictionary;
fn failures(t: Test&) {
    var values: dictionary<i64, i64> = dictionary<i64, i64> {};
    values.insert(1, 0);
    t.it("some") { t.equal(!values.get(2), false, "some"); };
    t.it("none") { t.check(!values.get(1), "none"); };
    t.it("require") { let v = t.require_some(values.get(2), "required"); t.equal(v, 0); };
    t.it("true") { t.check(false); };
    t.it("empty") { t.equal("x".len, 0); };
    t.it("not_empty") { t.check("".len > 0); };
    t.it("false") { t.equal(true, false); };
    t.it("sorted") { t.is_sorted([3, 2]); };
    t.it("unique") { t.is_unique([1, 2, 1]); };
    t.it("counts") { t.items_equal([1, 2, 2], [1, 1, 2], Items.Multiset); };
    t.it("file") { t.check(file_exists(".")); };
    t.it("dir") { t.check(is_dir("README.md")); };
}
