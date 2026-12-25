import testing from "../../testing";
// m1: two t.each tables in one test; row IDs use global case numbers, while
// the callback argument is the local table offset.
fn test_two_tables(t: Test&) {
    t.each(2) { i => t.equal(i, 0); };
    t.each(2) { i => t.equal(i, 0); };
}
