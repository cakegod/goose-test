import testing from "../../testing";
fn xpass(t: Test&) { t.xfail("should fail") { t.equal("2", "2"); }; }
