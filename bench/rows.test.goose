import testing from "../testing";
import process from "../process";
// m5 benchmark: independent rows in one test function run serially.
fn rows(t: Test&) {
    for i in 4 {
        t.it(str("row", i)) {
            let _, _, _ = t.command(["/bin/sleep", "0.25"], ProcessOptions {});
        };
    }
}
