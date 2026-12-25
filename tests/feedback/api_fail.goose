import testing from "../../testing";
import dictionary;
fn test_failures(t: Test&) {
    var values: dictionary<i64, i64> = dictionary<i64, i64> {};
    values.insert(1, 0);
    t.named("some") { t.equal(!values.get(2), false, "some"); };
    t.named("none") { t.check(!values.get(1), "none"); };
    t.named("require") { let v = t.require_some(values.get(2), "required"); t.equal(v, 0); };
    t.named("true") { t.check(false); };
    t.named("empty") { t.equal("x".len, 0); };
    t.named("not_empty") { t.check("".len > 0); };
    t.named("false") { t.equal(true, false); };
    t.named("sorted") { t.is_sorted([3, 2]); };
    t.named("unique") { t.is_unique([1, 2, 1]); };
    t.named("counts") { t.items_equal([1, 2, 2], [1, 1, 2], Items.Multiset); };
    t.named("file") { t.check(file_exists(".")); };
    t.named("dir") { t.check(is_dir("README.md")); };
}
