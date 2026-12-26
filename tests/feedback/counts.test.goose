import testing from "../../testing";
// M9: separate function, row/iteration, assertion and outcome counters.
fn rows(t: Test&) { t.each(3) { i => t.check(true); }; }
fn plain(t: Test&) { t.equal(1, 1); }
