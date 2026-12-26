import testing from "../testing";
import process from "../process";
import one from "./helpers";
// m5 benchmark: the same four jobs split into test functions can run in parallel.
fn a(t: Test&) { one(t); }
fn b(t: Test&) { one(t); }
fn c(t: Test&) { one(t); }
fn d(t: Test&) { one(t); }
