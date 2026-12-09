# ARA 327 — Otimização Numérica (Zig 0.17.1)
ZIG ?= $(HOME)/zig-0.17.1/zig

.PHONY: build test clean run demo

build:
	$(ZIG) build

test:
	$(ZIG) build test

clean:
	rm -rf zig-out .zig-cache

run: build
	./zig-out/bin/ara327

demo: build
	./zig-out/bin/ara327 demo
