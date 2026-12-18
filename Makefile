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
