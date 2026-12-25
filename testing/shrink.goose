import .generate;
// Custom shrinker: Shrink(value) returns (next candidate, keep going), and the
// trailing Accept predicate returns true when the property holds. The chain is
// followed within budget, accepting only failing candidates, then reports the
// seed, original input and final shrunk value.
fn check_shrink<Value, Shrink, Accept>(t, input: Value, budget: i64 = 256, file: u8[:] = src_file(), line: i64 = src_line()) {
    gt_record(t);
    if budget < 0 { gt_fail_raw(t, "invalid shrink budget", file, line, "check_shrink"); }
    if Accept(input) { return; }
    var best = input;
    var current = input;
    var remaining = budget;
    while remaining > 0 {
        let candidate, more = Shrink(current);
        if !more { break; }
        current = candidate;
        remaining--;
        if !Accept(candidate) { best = candidate; }
    }
    gt_fail_raw(t, str("--seed ", t.seed, ": counterexample ", show(input), ", shrunk to ", show(best)), file, line, "check_shrink");
}
// A monotone predicate permits binary search for the first failing value.
fn check_int_monotone<Accept>(t, n: i64, low: i64, high: i64, file: u8[:] = src_file(), line: i64 = src_line()) {
    if low > high { t.gt_fail_raw("expected low <= high", file, line); }
    t.property(n, file, line) { r =>
        let value = random_inclusive(r, low, high);
        gt_record(t);
        if !Accept(value) {
            var lo = low; var hi = value;
            while lo < hi {
                let mid = lo + (((hi as u64) - (lo as u64)) / 2) as i64;
                if Accept(mid) { lo = mid + 1; } else { hi = mid; }
            }
            gt_fail_raw(t, str("counterexample ", value, ", shrunk to ", lo), file, line, "check_int_monotone");
        }
    };
}
fn boundary_ints(low: i64, high: i64) -> i64[>..] {
    if low > high { return []; }
    var raw: i64[>..] = [];
    raw.push(low);
    if low < high { raw.push(low + 1); }
    raw.push(-1); raw.push(0); raw.push(1); raw.push(high);
    if high > low { raw.push(high - 1); }
    var out: i64[>..] = [];
    for value in raw {
        if value < low || value > high { continue; }
        var seen = false;
        for previous in out { if previous == value { seen = true; break; } }
        if !seen { out.push(value); }
    }
    sort(out);
    return out;
}
fn check_int_boundaries<Accept>(t, low: i64, high: i64, file: u8[:] = src_file(), line: i64 = src_line()) {
    let values = boundary_ints(low, high);
    t.each(values, "", file, line) { value =>
        gt_record(t);
        if !Accept(value) { gt_fail_raw(t, str("boundary counterexample ", value), file, line, "check_int_boundaries"); }
    };
}
// Arbitrary (not only monotone) integer property with deterministic shrinking
// toward the low bound and seed/case replay. Failures report the minimal local
// counterexample found by deleting half the distance to low at each step.
fn check_int_range<Accept>(t, n: i64, low: i64, high: i64, budget: i64 = 4096, file: u8[:] = src_file(), line: i64 = src_line()) {
    if low > high { t.gt_fail_raw("expected low <= high", file, line); }
    if n <= 0 { t.fail("empty parameter range", file, line); }
    if budget < 0 { t.gt_fail_raw("invalid shrink budget", file, line); }
    t.generated(n, file, line) { i =>
        let r = property_rng(t.seed, i);
        let value = random_inclusive(r, low, high);
        gt_record(t);
        if !Accept(value) {
            var best = value;
            var changed = true;
            let distance = (value as u64) - (low as u64);
            if distance <= budget as u64 {
                // Exhaustive scan inside the budget guarantees the smallest
                // failing value in [low, value], including non-monotone predicates.
                var candidate = low;
                while candidate <= value {
                    if !Accept(candidate) { best = candidate; break; }
                    if candidate == value { break; }
                    candidate++;
                }
                changed = false;
            }
            while changed {
                changed = false;
                if best != low && !Accept(low) { best = low; changed = true; continue; }
                if best > low {
                    let span = (best as u64) - (low as u64);
                    var delta = (span / 2) as i64;
                    if delta < 1 { delta = 1; }
                    let candidate = best - delta;
                    if !Accept(candidate) { best = candidate; changed = true; }
                }
            }
            gt_fail_raw(t, str("counterexample ", value, ", shrunk to ", best, " (range ", low, "..", high, ")"), file, line, "check_int_range");
        }
    };
}
// Deterministic multi-variable integer shrinker. Small domains are scanned
// exhaustively for the lexicographically smallest failing (a, b); larger
// domains shrink each coordinate toward its low bound and keep failures only.
fn check_int_pair<Accept>(t, n: i64, a_low: i64, a_high: i64, b_low: i64, b_high: i64, budget: i64 = 4096, file: u8[:] = src_file(), line: i64 = src_line()) {
    if a_low > a_high || b_low > b_high { t.gt_fail_raw("expected valid property ranges", file, line); }
    if n <= 0 { t.fail("empty parameter range", file, line); }
    if budget < 0 { t.gt_fail_raw("invalid shrink budget", file, line); }
    t.generated(n, file, line) { i =>
        let r = property_rng(t.seed, i);
        let a = random_inclusive(r, a_low, a_high);
        let b = random_inclusive(r, b_low, b_high);
        gt_record(t);
        if !Accept(a, b) {
            var best_a = a; var best_b = b;
            let a_span = (a_high as u64) - (a_low as u64);
            let b_span = (b_high as u64) - (b_low as u64);
            if a_span <= budget as u64 && b_span <= budget as u64 && a_span + 1 <= (budget as u64) / (b_span + 1) {
                var found = false;
                var candidate_a = a_low;
                while !found && candidate_a <= a_high {
                    var candidate_b = b_low;
                    while candidate_b <= b_high {
                        if !Accept(candidate_a, candidate_b) {
                            best_a = candidate_a; best_b = candidate_b; found = true; break;
                        }
                        if candidate_b == b_high { break; }
                        candidate_b++;
                    }
                    if candidate_a == a_high { break; }
                    candidate_a++;
                }
            } else {
                var changed = true;
                while changed {
                    changed = false;
                    if best_a != a_low && !Accept(a_low, best_b) { best_a = a_low; changed = true; continue; }
                    if best_a > a_low {
                        let span = (best_a as u64) - (a_low as u64);
                        var delta = (span / 2) as i64;
                        if delta < 1 { delta = 1; }
                        let candidate = best_a - delta;
                        if !Accept(candidate, best_b) { best_a = candidate; changed = true; continue; }
                    }
                    if best_b != b_low && !Accept(best_a, b_low) { best_b = b_low; changed = true; continue; }
                    if best_b > b_low {
                        let span = (best_b as u64) - (b_low as u64);
                        var delta = (span / 2) as i64;
                        if delta < 1 { delta = 1; }
                        let candidate = best_b - delta;
                        if !Accept(best_a, candidate) { best_b = candidate; changed = true; }
                    }
                }
            }
            gt_fail_raw(t, str("counterexample (", a, ", ", b, "), shrunk to (", best_a, ", ", best_b, ")"), file, line, "check_int_pair");
        }
    };
}
// Delete chunks, then individual bytes. The budget bounds expensive predicates.
// This also works for non-monotone predicates. Never report a passing candidate.
fn check_bytes<Accept>(t, input: u8[:], budget: i64 = 256, file: u8[:] = src_file(), line: i64 = src_line()) {
    gt_record(t);
    if budget < 0 { gt_fail_raw(t, "invalid shrink budget", file, line, "check_bytes"); }
    if Accept(input) { return; }
    var best = str(input);
    var size = best.len;
    var remaining = budget;
    while size > 0 && remaining > 0 {
        var start = 0;
        while start + size <= best.len && remaining > 0 {
            let candidate = str(best[..start], best[start + size..]);
            remaining--;
            if !Accept(candidate) { best = copy(candidate); } else { start += if size == 1 { 1 } else { size }; }
        }
        size /= 2;
    }
    gt_fail_raw(t, str("--seed ", t.seed, ": counterexample ", input.len, " bytes, shrunk to ", best.len, " bytes: ", show(best[..])), file, line, "check_bytes");
}
