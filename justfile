# oshot — Task Runner

src := "src"
bin := "oshot"
# odinfmt ships with ols; set ODINFMT to its path when it is not on PATH.
odinfmt := env("ODINFMT", "odinfmt")
# nfpm packages .deb, .rpm, and .pkg.tar.zst; set NFPM when it is not on PATH.
nfpm := env("NFPM", "nfpm")
version := `git describe --tags --abbrev=0 2>/dev/null || echo "0.2.0"`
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

# Build portable Linux release binary and .tar.gz archive for <arch> (amd64).
package-tarball arch="amd64" ver=version: gnome-extension
	#!/usr/bin/env bash
	set -euo pipefail
	if [[ "{{arch}}" != "amd64" ]]; then
		echo "error: unsupported arch '{{arch}}' (only amd64 is currently supported)" >&2
		exit 1
	fi
	ver_clean="{{ver}}"
	ver_clean="${ver_clean#v}"
	bin_dir="dist/{{bin}}_linux_{{arch}}"
	stage_dir="dist/stage_linux_{{arch}}"
	rm -rf "$bin_dir" "$stage_dir"
	mkdir -p "$bin_dir" "$stage_dir"
	odin build {{src}} -out:"$bin_dir/{{bin}}" -o:speed -lto:thin -min-link-libs -microarch:generic -define:OSHOT_VERSION="${ver_clean}" {{vet_flags}}
	got_ver=$("$bin_dir/{{bin}}" version)
	if [[ "$got_ver" != "{{bin}} ${ver_clean}" ]]; then
		echo "error: expected '{{bin}} ${ver_clean}', got '${got_ver}'" >&2
		exit 1
	fi
	status=0
	usage=$("$bin_dir/{{bin}}" 2>&1) || status=$?
	test "$status" -eq 2
	grep -Fq 'usage: oshot <command>' <<< "$usage"
	install -Dm755 "$bin_dir/{{bin}}" "$stage_dir/{{bin}}"
	tar -C "$stage_dir" -czf "dist/{{bin}}-${ver_clean}-{{arch}}.tar.gz" {{bin}}
	rm -rf "$stage_dir"

# Build .deb, .rpm, and Arch .pkg.tar.zst packages via nFPM for <arch>.
package arch="amd64" ver=version: (package-tarball arch ver)
	#!/usr/bin/env bash
	set -euo pipefail
	nfpm_bin="{{nfpm}}"
	if ! command -v "$nfpm_bin" >/dev/null 2>&1; then
		if [[ -x "${HOME}/go/bin/nfpm" ]]; then
			nfpm_bin="${HOME}/go/bin/nfpm"
		else
			echo "error: nfpm is required for 'just package' (install via: go install github.com/goreleaser/nfpm/v2/cmd/nfpm@v2.49.0)" >&2
			exit 1
		fi
	fi
	ver_clean="{{ver}}"
	ver_clean="${ver_clean#v}"
	cfg="$(mktemp /tmp/oshot-nfpm.XXXXXX.yaml)"
	trap 'rm -f "$cfg"' EXIT
	sed -e "s|\${ARCH}|{{arch}}|g" -e "s|\${VERSION}|${ver_clean}|g" packaging/nfpm.yaml > "$cfg"
	"$nfpm_bin" package --config "$cfg" --packager deb --target "dist/{{bin}}-${ver_clean}-{{arch}}.deb"
	"$nfpm_bin" package --config "$cfg" --packager rpm --target "dist/{{bin}}-${ver_clean}-{{arch}}.rpm"
	"$nfpm_bin" package --config "$cfg" --packager archlinux --target "dist/{{bin}}-${ver_clean}-{{arch}}.pkg.tar.zst"

# Remove build artifacts.
clean:
	rm -rf build dist
