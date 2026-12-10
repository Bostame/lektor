.PHONY: help gateway-install gateway-dev gateway-test gateway-lint docker-up docker-down macos-build macos-run

help:
	@echo "Lektor — Self-Hosted AI Writing Assistant"
	@echo ""
	@echo "Gateway (Homelab):"
	@echo "  make gateway-install   Install Python gateway in a local .venv"
	@echo "  make gateway-dev       Run gateway locally with auto-reload"
	@echo "  make gateway-test      Run gateway unit & API tests"
	@echo "  make gateway-lint      Run ruff linter & formatter check"
	@echo "  make docker-up         Build and start gateway container"
	@echo "  make docker-down       Stop gateway container"
	@echo ""
	@echo "macOS Client:"
	@echo "  make macos-build       Build native SwiftUI menu-bar app"
	@echo "  make macos-run         Run native SwiftUI menu-bar app"

gateway-install:
	cd gateway && python3 -m venv .venv && .venv/bin/pip install -e ".[dev]"

gateway-dev:
	cd gateway && .venv/bin/uvicorn lektor_gateway.main:create_app --factory --reload --host 0.0.0.0 --port 8090

gateway-test:
	cd gateway && .venv/bin/pytest -v

gateway-lint:
	cd gateway && .venv/bin/ruff check src tests

docker-up:
	docker compose up -d --build

docker-down:
	docker compose down

macos-build:
	cd clients/macos && swift build -c release

macos-run:
	cd clients/macos && swift run LektorMac
