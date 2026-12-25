SCRIPTS := rootfs/usr/local/sbin/agent-host-init rootfs/usr/local/lib/agent-host/provision-user \
	rootfs/usr/local/lib/agent-host/install-clis rootfs/usr/local/lib/agent-host/t3-server rootfs/usr/local/lib/agent-host/sync-loop \
	$(wildcard skills/*/*.sh) $(wildcard tests/*.sh)

.PHONY: check lint test

check: lint test ## Everything CI runs

lint: ## shellcheck every script
	shellcheck -x $(SCRIPTS)

test: ## Build the image and run the smoke test (needs Docker)
	docker build -t agent-host:test .
	tests/smoke.sh agent-host:test
