# oshot — Task Runner

src := "src"
bin := "oshot"
# odinfmt ships with ols; set ODINFMT to its path when it is not on PATH.
odinfmt := env("ODINFMT", "odinfmt")
vet_flags := "-vet -vet-style -vet-semicolon -vet-tabs -vet-using-param -vet-nil-deref -vet-uninitialized -vet-atomic-access -disallow-do -warnings-as-errors"

# List available recipes.
default:
	@just --list

# Build the GNOME Shell module that Odin embeds in the executable.
gnome-extension:
	#!/usr/bin/env bash
	set -euo pipefail
	if [[ ! -x gnome/node_modules/.bin/rolldown || ! -x gnome/node_modules/.bin/tsc ]] ||
	   ! cmp -s gnome/package-lock.json gnome/node_modules/.oshot-package-lock; then
		npm --prefix gnome ci --ignore-scripts --no-audit --no-fund
		cp gnome/package-lock.json gnome/node_modules/.oshot-package-lock
	fi
	npm --prefix gnome run build

# Run the strict vet gate on the main package and every package below it.
check: gnome-extension
	#!/usr/bin/env bash
	set -euo pipefail
	odin check {{src}} {{vet_flags}}
	while IFS= read -r -d '' pkg; do
		odin check "$pkg" -no-entry-point {{vet_flags}}
	done < <(find {{src}} -mindepth 2 -name '*.odin' -printf '%h\0' | sort -zu)

# Run every package's @(test) procedures; a leak or bad free fails the test.
test: gnome-extension
	#!/usr/bin/env bash
	set -euo pipefail
	while IFS= read -r -d '' pkg; do
		odin test "$pkg" -define:ODIN_TEST_FAIL_ON_BAD_MEMORY=true {{vet_flags}}
	done < <(find {{src}} -name '*_test.odin' -printf '%h\0' | sort -zu)

# Format all Odin sources in place using odinfmt.json.
fmt:
	{{odinfmt}} -w -config:odinfmt.json {{src}}

# Build a debug binary with tracking allocator support.
build: gnome-extension
	mkdir -p build
	odin build {{src}} -out:build/{{bin}} -debug {{vet_flags}}

# Build a minimal-footprint release binary.
release: gnome-extension
	mkdir -p build
	odin build {{src}} -out:build/{{bin}} -o:speed -lto:thin -min-link-libs {{vet_flags}}

# Build and run the debug binary.
run *args: build
	./build/{{bin}} {{args}}

# Build the release binary and copy it to ~/.local/bin.
install: release
	mkdir -p ~/.local/bin
	install -m 0755 build/{{bin}} ~/.local/bin/{{bin}}
	@echo "installed ~/.local/bin/{{bin}}; run 'oshot gnome setup' and log out and in"

# Remove build artifacts.
clean:
	rm -rf build
