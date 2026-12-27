SCRIPTS := rootfs/usr/local/sbin/agent-host-init rootfs/usr/local/lib/agent-host/provision-user \
	rootfs/usr/local/lib/agent-host/t3-server rootfs/usr/local/lib/agent-host/sync-loop \
	$(wildcard skills/*/*.sh) $(wildcard tests/*.sh)
SCRIPTS += rootfs/usr/local/lib/agent-host/prune-scratch

.PHONY: check lint test test-paperless

check: lint test-paperless test ## Everything CI runs

lint: ## shellcheck every script
	shellcheck -x $(SCRIPTS)

test-paperless: ## Run the paperless skill against a stub server
	tests/paperless.sh

test: ## Build the image and run the smoke test (needs Docker)
	docker build -t agent-host:test .
	tests/smoke.sh agent-host:test
