import testing from "../../testing";
import dictionary;
fn test_failures(t: Test&) {
    var values: dictionary<i64, i64> = dictionary<i64, i64> {};
    values.insert(1, 0);
    t.named("some") { t.is_some(values.get(2), "some"); };
    t.named("none") { t.is_none(values.get(1), "none"); };
    t.named("require") { let v = t.require_some(values.get(2), "required"); t.equal(v, 0); };
    t.named("true") { t.is_true(false); };
    t.named("empty") { t.is_empty("x"); };
    t.named("not_empty") { t.is_not_empty(""); };
    t.named("false") { t.is_false(true); };
    t.named("sorted") { t.is_sorted([3, 2]); };
    t.named("unique") { t.is_unique([1, 2, 1]); };
    t.named("counts") { t.multiset_equal([1, 2, 2], [1, 1, 2]); };
    t.named("file") { t.is_file("."); };
    t.named("dir") { t.is_dir("README.md"); };
}
