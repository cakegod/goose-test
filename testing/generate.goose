import .control;
// Generated rows are t.each(n, true) { i, rng => ... }.
fn each<Body>(t, n: i64, generated: bool, site: Site = Site { src_file(), src_line() }) {
    if !generated { t.gt_fail_raw("use t.each(n, true) for generated rows", site.file, site.line); return; }
    t.gt_generated(n, site) { i, r => Body(i, r); };
}
fn gt_generated<Body>(t, n: i64, site: Site = Site { src_file(), src_line() }) {
    if t.has_generator || t.seen > 0 { t.gt_fail_raw("use one generated property per test function", site.file, site.line); }
    t.has_generator = true;
    if t.row_filter.len > 0 { t.gt_fail_raw("use --case for generated properties", site.file, site.line); }
    if n <= 0 { gt_record(t); t.gt_fail_raw("empty parameter range", site.file, site.line, "setup"); }
    if t.iteration >= 0 { t.check(false, "nested case ranges are ambiguous", site); }
    if t.selected >= 0 {
        if t.selected >= n { return; }
        if t.retry_rows && !t.retries.remove(generated_label(t.seed, t.selected)) { return; }
        t.iteration = t.selected; t.checks++;
        let before = t.assertions;
        if t.timed { t.case_start = clock_ns(); }
        t.in_generated = true;
        var state = property_rng(t.seed, t.selected); Body(t.selected, state);
        require_iteration_assertion(t, before);
        t.in_generated = false;
        t.iteration = -1;
        t.verified.push(RetryCase { t.seed, t.selected });
        return;
    }
    var cases: RetryCase[>..] = [];
    if t.retry.len > 0 {
        if t.prior.len == 0 { return; }
        for retry in t.prior {
            if retry.index >= n { continue; }
            if !t.retries.remove(generated_label(retry.seed, retry.index)) { continue; }
            cases.push(RetryCase { retry.seed, retry.index });
        }
    } else {
        for i in n { cases.push(RetryCase { t.seed, i }); }
    }
    t.in_generated = true;
    let original_seed = t.seed;
    var pending_passes: RetryCase[>..] = [];
    var emitted = false;
    for c in cases {
        t.seed = c.seed;
        t.iteration = c.index; t.checks++;
        let before = t.assertions;
        if t.timed { t.case_start = clock_ns(); }
        let state = property_rng(c.seed, c.index);
        var message = execute(t, false) { Body(c.index, state); };
        gt_apply_policy(t, message);
        if t.strict && message.len == 0 && before == t.assertions { message = "no assertions"; }
        let ns = if t.timed { clock_ns() - t.case_start } else { 0 };
        let label = generated_label(c.seed, c.index);
        if message.len == 0 && !t.pending_outcome && !t.skipped {
            if emitted {
                let row_ns = ns;
                t.rows.push(Row { id: RowId.Named { id: copy(label), label: copy(label) }, outcome: Outcome.Pass, ns: row_ns });
            } else {
                pending_passes.push(RetryCase { c.seed, c.index });
            }
            t.verified.push(RetryCase { c.seed, c.index });
            continue;
        }
        if t.pending_outcome {
            for p in pending_passes {
                let plabel = generated_label(p.seed, p.index);
                t.rows.push(Row { id: RowId.Named { id: copy(plabel), label: copy(plabel) }, outcome: Outcome.Pass });
            }
            pending_passes.clear(); emitted = true;
            t.rows.push(Row { id: RowId.Named { id: copy(label), label: copy(label) }, outcome: Outcome.Pending { message: copy(message) }, ns: ns });
            t.pending_outcome = false;
            t.verified.push(RetryCase { c.seed, c.index });
            continue;
        }
        if t.skipped {
            for p in pending_passes {
                let plabel = generated_label(p.seed, p.index);
                t.rows.push(Row { id: RowId.Named { id: copy(plabel), label: copy(plabel) }, outcome: Outcome.Pass });
            }
            pending_passes.clear(); emitted = true;
            t.rows.push(Row { id: RowId.Named { id: copy(label), label: copy(label) }, outcome: Outcome.Skip { message: copy(message) }, ns: ns });
            t.skipped = false;
            t.verified.push(RetryCase { c.seed, c.index });
            continue;
        }
        // A property failure is terminal for this property function, like a
        // failing row; expected/exempt rows continue to the next iteration.
        pending_passes.clear();
        t.rows.push(Row { id: RowId.Named { id: copy(label), label: copy(label) }, outcome: Outcome.Fail { message: copy(message) }, ns: ns });
        t.failed = true;
        if t.selected < 0 && t.retry.len == 0 {
            for retry in t.prior {
                if t.in_generated && retry.seed == c.seed && retry.index >= 0 && retry.index < c.index { t.verified.push(RetryCase { retry.seed, retry.index }); }
            }
        }
        t.in_generated = false; t.iteration = -1; t.seed = original_seed;
        return "" from execute;
    }
    t.in_generated = false;
    t.iteration = -1;
    t.seed = original_seed;
    for retry in t.prior {
        if retry.seed == original_seed && retry.index >= 0 && retry.index < n { t.verified.push(RetryCase { retry.seed, retry.index }); }
    }
}
fn property_rng(seed: i64, index: i64) -> rng {
    return rng { s: ((seed as u64) * 11400714819323198485) ^ (index as u64) ^ (0x1e3779b97f4a7c15) };
}
fn random_inclusive(r: rng&, low: i64, high: i64) -> i64 {
    let span = (high as u64) - (low as u64) + 1;
    if span == 0 { return rand_u64(r) as i64; }
    return ((low as u64) + rand_u64(r) % span) as i64;
}
// A deterministic two-variable property. Failures report both values via
// context and retain the seed/case label for --failed replay.
fn property_int_pair<Body>(t, n: i64, a_low: i64, a_high: i64, b_low: i64, b_high: i64, site: Site = Site { src_file(), src_line() }) {
    if a_low > a_high || b_low > b_high { t.gt_fail_raw("expected valid property ranges", site.file, site.line); }
    t.gt_generated(n, site) { _, r =>
        let a = random_inclusive(r, a_low, a_high);
        let b = random_inclusive(r, b_low, b_high);
        t.gt_context("a", a) { t.gt_context("b", b) { Body(a, b); }; };
    };
}
// Deterministic structured byte-string generator for parser/format tests.
// Alphabet bytes are chosen uniformly; length is in 0..max_len.
fn property_bytes<Body>(t, n: i64, alphabet: u8[:], max_len: i64, site: Site = Site { src_file(), src_line() }) {
    if alphabet.len == 0 { t.gt_fail_raw("expected nonempty alphabet", site.file, site.line); }
    if max_len < 0 { t.gt_fail_raw("expected nonnegative max length", site.file, site.line); }
    t.gt_generated(n, site) { _, r =>
        let length = (rand_u64(r) % ((max_len as u64) + 1)) as i64;
        var out: u8[>..] = [];
        for i in length {
            out.push(alphabet[(rand_u64(r) % (alphabet.len as u64)) as i64]);
        }
        Body(out);
    };
}
