import testing;
import std;
// A failed generated iteration must not include earlier iteration time.
fn test_timing(t: Test&) {
    t.generated(2) { i =>
        if i == 0 {
            let start = clock_ns();
            while clock_ns() - start < 120000000 {}
            t.is_true(true);
        } else {
            t.is_true(false);
        }
    };
}
