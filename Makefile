SHELL := /bin/zsh
GO ?= go
BUILD_DIR := build
BIN_DIR := $(BUILD_DIR)/bin

.PHONY: core test app pkg clean

core:
	GO=$(GO) ./scripts/build-core.sh $(BIN_DIR)

test:
	cd core && $(GO) test ./...

app:
	./scripts/build-app.sh

pkg: core app
	./scripts/build-pkg.sh

clean:
	rm -rf $(BUILD_DIR) dist app/.build
