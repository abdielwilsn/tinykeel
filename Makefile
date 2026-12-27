VERSION ?= $(shell git describe --tags --always --dirty 2>/dev/null || echo dev)
LDFLAGS := -s -w -X main.version=$(VERSION)
GO_IMAGE := golang:1.26

.PHONY: build release dev test vet docker-release clean

# Binary for this machine.
build:
	CGO_ENABLED=0 go build -trimpath -ldflags "$(LDFLAGS)" -o dist/tinykeel ./cmd/tinykeel

# Static Linux binaries for servers, plus the SHA256SUMS the installer verifies against.
# When cutting a release, upload all of dist/ — both binaries AND SHA256SUMS — to the GitHub release.
release:
	CGO_ENABLED=0 GOOS=linux GOARCH=amd64 go build -trimpath -ldflags "$(LDFLAGS)" -o dist/tinykeel-linux-amd64 ./cmd/tinykeel
	CGO_ENABLED=0 GOOS=linux GOARCH=arm64 go build -trimpath -ldflags "$(LDFLAGS)" -o dist/tinykeel-linux-arm64 ./cmd/tinykeel
	cd dist && { command -v sha256sum >/dev/null 2>&1 && sha256sum tinykeel-linux-amd64 tinykeel-linux-arm64 || shasum -a 256 tinykeel-linux-amd64 tinykeel-linux-arm64; } > SHA256SUMS

# Run the panel locally without touching your machine: commands are printed, not run.
dev:
	go run ./cmd/tinykeel serve --dry-run --addr 127.0.0.1:8090 --data ./.data

test:
	go test ./...

vet:
	go vet ./...

# Build the Linux binaries without Go installed locally.
docker-release:
	docker run --rm -v "$(CURDIR)":/src -w /src -e VERSION=$(VERSION) $(GO_IMAGE) make release

clean:
	rm -rf dist .data
