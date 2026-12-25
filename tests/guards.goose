import testing from "../testing";
import process from "../process";
fn test_return(t: Test&) { t.count(Count.Cases, 3); t.each(3) { i => t.check(true); if i == 1 { return; } }; }
fn test_property(t: Test&) { t.generated(3) { i, _ => t.check(i != 1); }; }
fn test_precision(t: Test&) { t.json_equal("9223372036854775808", "9223372036854775809"); }
fn test_signal(t: Test&) { let _, _, _ = t.command(["/bin/sh", "-c", "kill -TERM $$"], ProcessOptions {}, Exit.Code { 143 }); }
