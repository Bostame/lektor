.PHONY: help setup benchmark ios-setup gateway-install gateway-dev gateway-test gateway-lint gateway-service-install gateway-service-uninstall docker-up docker-down macos-build macos-test macos-bundle macos-dmg macos-run browser-test browser-harper browser-package browser-package-firefox release-artifacts

help:
	@echo "Lektor — Self-Hosted AI Writing Assistant"
	@echo ""
	@echo "Quick Start:"
	@echo "  make setup                     Run guided interactive installer (privacy + provider + clients)"
	@echo "  make benchmark                 Benchmark EN + DE latency across Gateway or local Ollama/MLX"
	@echo "  make ios-setup                 Print copy-paste iPhone/iPad Shortcut URLs & headers"
	@echo ""
	@echo "Gateway (Self-Hosted / Local):"
	@echo "  make gateway-install   Install Python gateway in an isolated .venv"
	@echo "  make gateway-dev               Run gateway locally with auto-reload"
	@echo "  make gateway-service-install   Install silent macOS background service (auto-start)"
	@echo "  make gateway-service-uninstall Stop and remove macOS background service"
	@echo "  make gateway-test      Run gateway unit, API & MCP tests"
	@echo "  make gateway-lint      Run ruff linter check"
	@echo "  make docker-up         Build and start gateway container"
	@echo "  make docker-down       Stop gateway container"
	@echo ""
	@echo "macOS Client:"
	@echo "  make macos-test        Run LektorCore Swift unit tests"
	@echo "  make macos-build       Build native SwiftUI menu-bar app"
	@echo "  make macos-bundle      Package standalone dist/Lektor.app (no Dock icon)"
	@echo "  make macos-dmg         Package drag-to-Applications .dmg installer"
	@echo "  make macos-run         Run native SwiftUI menu-bar app"
	@echo "  make browser-test      Run Browser Extension 0 ms local_checker.js unit tests"
	@echo "  make browser-package   Package Chrome Web Store dist/lektor-browser-extension.zip"
	@echo "  make browser-package-firefox Package Firefox AMO dist/lektor-browser-extension-firefox.zip"
	@echo "  make release-artifacts Build both macOS app & browser extension release zips"

setup:
	bash scripts/setup.sh

benchmark:
	gateway/.venv/bin/python scripts/benchmark.py

ios-setup:
	bash clients/ios-shortcuts/print-setup.sh

gateway-install:
	cd gateway && python3 -m venv .venv && .venv/bin/pip install -e ".[dev]"

gateway-dev:
	cd gateway && .venv/bin/uvicorn lektor_gateway.main:create_app --factory --reload --host 0.0.0.0 --port 8090

gateway-test:
	cd gateway && .venv/bin/pytest -v

gateway-lint:
	cd gateway && .venv/bin/ruff check src tests

gateway-service-install:
	bash gateway/scripts/install-macos-service.sh

gateway-service-uninstall:
	bash gateway/scripts/uninstall-macos-service.sh

docker-up:
	docker compose up -d --build

docker-down:
	docker compose down

macos-test:
	cd clients/macos && swift run LektorCoreTests

macos-build:
	cd clients/macos && swift build -c release

macos-bundle:
	bash clients/macos/scripts/bundle-app.sh

VERSION ?= 0.7.6

macos-dmg: macos-bundle
	bash clients/macos/scripts/package-dmg.sh $(VERSION)

macos-run:
	cd clients/macos && swift run LektorMac

browser-test:
	node --test clients/browser/local_checker.test.mjs

browser-harper:
	bash scripts/fetch-harper-wasm.sh

browser-package:
	mkdir -p dist
	rm -f dist/lektor-browser-extension.zip
	tmp_dir=$$(mktemp -d) && cp -R clients/browser/manifest.json clients/browser/background.js clients/browser/content.js clients/browser/local_checker.js clients/browser/popup.html clients/browser/popup.js clients/browser/icons clients/browser/_locales "$$tmp_dir/" && (test -d clients/browser/vendor/harper && mkdir -p "$$tmp_dir/vendor" && cp -R clients/browser/vendor/harper "$$tmp_dir/vendor/" || true) && cp LICENSE NOTICE THIRD_PARTY_LICENSES.md "$$tmp_dir/" && (cd "$$tmp_dir" && zip -qr "$(CURDIR)/dist/lektor-browser-extension.zip" . -x "*.DS_Store") && rm -rf "$$tmp_dir"
	@echo "✓ Created dist/lektor-browser-extension.zip"

browser-package-firefox:
	mkdir -p dist
	rm -f dist/lektor-browser-extension-firefox.zip
	tmp_dir=$$(mktemp -d) && cp -R clients/browser/background.js clients/browser/content.js clients/browser/local_checker.js clients/browser/popup.html clients/browser/popup.js clients/browser/icons clients/browser/_locales "$$tmp_dir/" && (test -d clients/browser/vendor/harper && mkdir -p "$$tmp_dir/vendor" && cp -R clients/browser/vendor/harper "$$tmp_dir/vendor/" || true) && cp clients/browser/manifest.firefox.json "$$tmp_dir/manifest.json" && cp LICENSE NOTICE THIRD_PARTY_LICENSES.md "$$tmp_dir/" && (cd "$$tmp_dir" && zip -qr "$(CURDIR)/dist/lektor-browser-extension-firefox.zip" . -x "*.DS_Store") && rm -rf "$$tmp_dir"
	@echo "✓ Created dist/lektor-browser-extension-firefox.zip"

release-artifacts: macos-bundle browser-package browser-package-firefox
	cd dist && zip -r Lektor-macOS-Universal.zip Lektor.app -x "*.DS_Store"
	@echo "✓ Release artifacts ready in dist/"
