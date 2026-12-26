import testing;
import std;
// A failed generated iteration must not include earlier iteration time.
fn timing(t: Test&) {
    t.each(2, true) { i, _ =>
        if i == 0 {
            let start = clock_ns();
            while clock_ns() - start < 120000000 {}
            t.check(true);
        } else {
            t.check(false);
        }
    };
}
