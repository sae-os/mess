.DEFAULT_GOAL := build
.PHONY: build run test check fmt fmt-check lint clean help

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
	@echo 'build (default) | run ARGS="..." | test | check | fmt | fmt-check | lint | clean | help'
