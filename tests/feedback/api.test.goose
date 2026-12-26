import testing from "../../testing";
import process from "../../process";
import dictionary;
import api_fixtures from "./helpers";
fn helpers(t: Test&) { fixtures(t); }
fn optional(t: Test&) {
    var values: dictionary<i64, i64> = dictionary<i64, i64> {};
    values.insert(1, 0);
    t.equal(!values.get(1), false);
    t.check(!values.get(2));
    let value = t.require_some(values.get(1));
    t.equal(value, 0);
}
fn collections(t: Test&) {
    t.check(true);
    t.equal(false, false);
    t.is_sorted([1, 2, 2]);
    t.is_unique([1, 2, 3]);
    t.items_equal([1, 2, 1], [1, 1, 2], Items.Multiset);
}
