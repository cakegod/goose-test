import testing from "../testing";
import process from "../process";
fn early_return(t: Test&) { t.count(Count.Cases, 3); t.each(3) { i => t.check(true); if i == 1 { return; } }; }
fn property(t: Test&) { t.each(3, true) { i, _ => t.check(i != 1); }; }
fn precision(t: Test&) { t.json_equal("9223372036854775808", "9223372036854775809"); }
fn signal(t: Test&) { let _, _, _ = t.command(["/bin/sh", "-c", "kill -TERM $$"], ProcessOptions {}, Exit.Code { 143 }); }
