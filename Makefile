# Homelab: one entry point for everyday jobs. `make` lists them.
# Nothing here changes the cluster; deploying is merging to main (Flux).

SHELL := /usr/bin/env bash
# SSH name of the k3s server, for dry-run (override: make dry-run SERVER1=ls1)
SERVER1 ?= server1

.DEFAULT_GOAL := help
.PHONY: help lint lint-% status dry-run new-app backup-secrets setup-dev

help: ## Show this list
	@grep -hE '^[a-z%-]+:.*## ' $(MAKEFILE_LIST) | awk -F':.*## ' '{printf "  \033[36mmake %-16s\033[0m %s\n", $$1, $$2}'

lint: ## Run every check (YAML, manifests, shell, secrets, docs, app wiring)
	@./scripts/lint.sh

lint-%: ## Run one check: lint-yaml, lint-k8s, lint-shell, lint-secrets, lint-docs, lint-apps
	@./scripts/lint.sh $*

status: ## Health and drift check of the live servers (read-only)
	@./scripts/check-state.sh --quiet

dry-run: ## Server-side dry run of everything Flux would apply (read-only)
	@for d in infrastructure apps; do echo "== $$d"; \
	  kustomize build $$d | ssh $(SERVER1) 'KUBECONFIG=~/.kube/config kubectl apply --server-side --force-conflicts --field-manager=make-dry-run --dry-run=server -f -' \
	    | grep -vE ' (unchanged|configured|serverside-applied) \(server dry run\)$$' || true; done
	@echo "dry run done (only problems are listed above)"

new-app: ## Scaffold an app: make new-app NAME=foo IMAGE=repo/foo:1.2.3 PORT=8080
	@[ -n "$(NAME)" ] && [ -n "$(IMAGE)" ] && [ -n "$(PORT)" ] || { echo "usage: make new-app NAME=foo IMAGE=repo/foo:1.2.3 PORT=8080"; exit 2; }
	@./scripts/new-app.sh "$(NAME)" "$(IMAGE)" "$(PORT)"

backup-secrets: ## Refresh the encrypted secrets bundle (after any secret change)
	@./scripts/backup-secrets.sh

setup-dev: ## Install the lint tools (macOS/Homebrew) and the git pre-commit hook
	brew install yamllint kustomize kubeconform shellcheck gitleaks markdownlint-cli2 pre-commit
	pre-commit install
