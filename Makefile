.PHONY: setup test check bench
setup:
	tools/goose install
check:
	bash tests/names.sh
	tools/goose format --check discover.goose testing process examples tests benchmarks
	tools/goose check discover.goose --offline
test: check
	@rc=0; for suite in check portable hostile cache feedback agent review regress_review process_review project_review soundness_review runner_review api_review perf_review c1_review golden optimization; do \
		echo "Running tests/$$suite.sh"; \
		bash "tests/$$suite.sh" || { echo "FAILED tests/$$suite.sh" >&2; rc=1; }; \
	done; exit $$rc
bench:
	tools/goose build benchmarks/assertions.goose --offline -o .cache/goose/assertions
	@for mode in raw assert generated; do .cache/goose/assertions $$mode || exit 1; done
	bash benchmarks/runner.sh
