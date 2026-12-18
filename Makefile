.DEFAULT_GOAL := build
.PHONY: test-unit test-integration  build run test check fmt fmt-check lint clean help

build:
	dune build
run:
	dune exec mess -- $(ARGS)
test:
	dune runtest
check: build test fmt-check lint
fmt:
	dune fmt || dune build @fmt
fmt-check:
	dune build @fmt
lint:
	reuse lint
clean:
	dune clean
help:
	@echo 'build (default) | run ARGS="..." | test | test-unit | test-integration | check | fmt | fmt-check | lint | clean | help'
	@echo "test-safety | test-recovery | test-concurrency | test-fuzz | test-stress | test-extended"
	@echo "bench [PROJECTS=10|100|1000] | bench-all | bench-compare BASELINE=path | bench-quick"

test-unit test-integration:
	dune build @$@

.PHONY: test-safety
test-safety:
	dune build @test-safety

.PHONY: test-recovery
test-recovery:
	dune build --force @test-recovery

.PHONY: test-concurrency
test-concurrency:
	dune build --force @test-concurrency

.PHONY: test-fuzz
test-fuzz:
	dune build --force @test-fuzz

.PHONY: test-stress
test-stress:
	dune build --force @test-stress

.PHONY: test-extended
test-extended:
	dune build --force @test-safety @test-recovery @test-concurrency @test-fuzz @test-stress

PROJECTS ?= 10
export PROJECTS
.PHONY: bench bench-all
bench: build
	python3 -B test/bench.py _build/default/bin/main.exe "$$PROJECTS" _build/benchmarks
bench-all: build
	@set -e; for n in 10 100 1000; do \
		python3 -B test/bench.py _build/default/bin/main.exe "$$n" _build/benchmarks; \
	done

export BASELINE
.PHONY: bench-compare bench-quick
bench-compare bench-quick: build
	case "$$PROJECTS" in 10|100|1000) ;; *) echo "Expected 10, 100 or 1000"; exit 2;; esac
	mkdir -p _build/benchmarks
	_build/default/test/bench_state.exe "$$PROJECTS" > "_build/benchmarks/state-$$PROJECTS.json"
	python3 -B test/focused.py $(@:bench-%=%) _build/default/bin/main.exe "$$PROJECTS"
