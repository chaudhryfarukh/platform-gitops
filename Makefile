SHELL := bash
.SHELLFLAGS := -euo pipefail -c
.DEFAULT_GOAL := help
MAKEFLAGS += --no-print-directory

K8S_VERSION ?= 1.35.0
ENVS        := staging prod
TF_ROOTS    := terraform/bootstrap terraform/environments/staging terraform/environments/prod
TF_DOCS     := $(wildcard terraform/modules/*) terraform/bootstrap
TF_TESTED   := $(patsubst %/tests,%,$(wildcard terraform/modules/*/tests))
CHART       := charts/ledgerflow
CHART_VALUES := ci/default-values.yaml render/rollout-values.yaml values-staging.yaml values-prod.yaml
MANIFESTS   := build/manifests
PYTHON      ?= python3
KUSTOMIZE   ?= kustomize build
# platform-config gets its per-cluster values from the root app; reuse them
# here (inside a loop over $$e) instead of keeping a second copy.
PLATFORM_CONFIG_SET = --set environment=$$e \
  --set region=$$(awk '$$1 == "region:" {print $$2; exit}' gitops/root/values-$$e.yaml) \
  --set roleArn=$$(awk '$$1 == "roleArn:" {print $$2; exit}' gitops/root/values-$$e.yaml)
CRD_SCHEMAS := https://raw.githubusercontent.com/datreeio/CRDs-catalog/main/{{.Group}}/{{.ResourceKind}}_{{.ResourceAPIVersion}}.json

KIND_CLUSTER   ?= ledgerflow
LEDGERFLOW_SRC ?= ../ledgerflow

.PHONY: help
help: ## List targets
	@grep -E '^[a-z0-9-]+:.*## ' $(MAKEFILE_LIST) | awk 'BEGIN {FS = ":.*## "} {printf "  %-16s %s\n", $$1, $$2}'

.PHONY: verify
verify: terraform chart policies rules lint ## Run every check that needs no cloud credentials

# --- Terraform --------------------------------------------------------------

.PHONY: terraform tf-fmt tf-validate tf-test tf-lint tf-docs tf-docs-check checkov
terraform: tf-fmt tf-validate tf-test tf-lint tf-docs-check checkov ## fmt, validate, test, tflint, docs and checkov

tf-fmt: ## terraform fmt -check
	terraform fmt -check -recursive -diff terraform

tf-validate: ## init (no backend) and validate every root module
	@for d in $(TF_ROOTS); do \
	  echo "== $$d"; \
	  terraform -chdir=$$d init -backend=false -input=false -lockfile=readonly >/dev/null; \
	  terraform -chdir=$$d validate; \
	done

tf-test: ## terraform test, offline with a mocked provider, for modules with a tests/ directory
	@for m in $(TF_TESTED); do \
	  echo "== $$m"; \
	  terraform -chdir=$$m init -backend=false -input=false >/dev/null; \
	  terraform -chdir=$$m test; \
	done

tf-lint: ## tflint over all modules and roots
	tflint --chdir=terraform --init --config=$(CURDIR)/terraform/.tflint.hcl
	tflint --chdir=terraform --recursive --config=$(CURDIR)/terraform/.tflint.hcl --format=compact

tf-docs: ## Regenerate the inputs/outputs tables in module READMEs
	@for m in $(TF_DOCS); do terraform-docs -c terraform/.terraform-docs.yml $$m >/dev/null; done

tf-docs-check: ## Fail if a module README is out of date
	@for m in $(TF_DOCS); do terraform-docs -c terraform/.terraform-docs.yml --output-check $$m >/dev/null; done

checkov: ## Static security analysis of the Terraform
	checkov -d terraform --framework terraform --quiet --compact --skip-download

# --- Helm and manifests -----------------------------------------------------

.PHONY: chart chart-lint manifests kubeconform addons
chart: chart-lint manifests kubeconform ## Lint charts, render everything, validate with kubeconform

chart-lint: ## helm lint every chart with every values file it is used with
	@for v in $(CHART_VALUES); do helm lint --strict --kube-version $(K8S_VERSION) $(CHART) -f $(CHART)/$$v; done
	helm lint --strict --kube-version $(K8S_VERSION) $(CHART) -f local/values-kind.yaml
	@for e in $(ENVS); do helm lint --strict gitops/root -f gitops/root/values-$$e.yaml; done
	@for e in $(ENVS); do helm lint --strict gitops/platform/platform-config $(PLATFORM_CONFIG_SET); done

manifests: ## Render all in-repo charts and kustomizations into build/manifests
	@mkdir -p $(MANIFESTS) && find $(MANIFESTS) -name '*.yaml' -delete
	@for v in $(CHART_VALUES); do \
	  helm template ledgerflow $(CHART) -n ledgerflow --kube-version $(K8S_VERSION) -f $(CHART)/$$v \
	    > $(MANIFESTS)/ledgerflow-$$(basename $$v .yaml).yaml; \
	done
	@helm template ledgerflow $(CHART) -n ledgerflow --kube-version $(K8S_VERSION) -f local/values-kind.yaml \
	  > $(MANIFESTS)/ledgerflow-kind.yaml
	@for e in $(ENVS); do \
	  helm template root gitops/root -f gitops/root/values-$$e.yaml > $(MANIFESTS)/apps-$$e.yaml; \
	  helm template platform-config gitops/platform/platform-config $(PLATFORM_CONFIG_SET) \
	    > $(MANIFESTS)/platform-config-$$e.yaml; \
	done
	@for f in gitops/bootstrap/*.yaml; do cp $$f $(MANIFESTS)/bootstrap-$$(basename $$f); done
	@cp local/postgres.yaml $(MANIFESTS)/local-postgres.yaml
	@$(KUSTOMIZE) observability > $(MANIFESTS)/observability.yaml
	@$(KUSTOMIZE) policies > $(MANIFESTS)/policies.yaml
	@ls $(MANIFESTS)

kubeconform: ## Validate build/manifests against Kubernetes and CRD schemas
	kubeconform -strict -summary -kubernetes-version $(K8S_VERSION) \
	  -schema-location default -schema-location '$(CRD_SCHEMAS)' $(MANIFESTS)/*.yaml

addons: ## Render upstream add-on charts with our values (needs the Helm repos)
	@for e in $(ENVS); do K8S_VERSION=$(K8S_VERSION) PYTHON=$(PYTHON) scripts/render-addons.sh $$e; done

# --- Admission policies -----------------------------------------------------

POLICIES := $(filter-out policies/kustomization.yaml,$(wildcard policies/*.yaml))
# The signature policy needs ghcr.io and Rekor for a pinned image; its offline
# paths are covered by the unit tests instead.
OFFLINE_POLICIES := $(filter-out policies/verify-image-signatures.yaml,$(POLICIES))

.PHONY: policies policies-test policies-check
policies: policies-test policies-check ## Unit-test the Kyverno policies, then run them on the rendered chart

policies-test: ## kyverno test against the fixtures in policies/tests
	kyverno test policies/tests --remove-color

# One file at a time: the CLI loads its resources into one fake cluster, and
# staging and prod renders share object names.
policies-check: manifests ## Every rendered ledgerflow manifest must pass the policies
	@for f in $(MANIFESTS)/ledgerflow-*.yaml; do \
	  echo "== $$f"; \
	  kyverno apply $(OFFLINE_POLICIES) --resource $$f --remove-color \
	    --crd-paths policies/tests/crds/rollout.yaml -f policies/tests/namespaces.yaml; \
	done

# --- Observability ----------------------------------------------------------

.PHONY: rules rules-test
rules: rules-test

rules-test: ## promtool check and unit-test the alerting rules
	$(PYTHON) scripts/extract-rules.py observability/rules build/observability
	promtool check rules build/observability/*.yaml
	promtool test rules observability/tests/*.yaml
	$(PYTHON) -m json.tool observability/dashboards/ledgerflow.json >/dev/null

# --- Repo hygiene -----------------------------------------------------------

.PHONY: lint yamllint actionlint
lint: yamllint actionlint ## yamllint and actionlint

yamllint:
	yamllint --strict .

actionlint:
	actionlint

# --- Local kind cluster -----------------------------------------------------

.PHONY: kind-up kind-image kind-down promote
kind-up: ## kind cluster + local PostgreSQL + the chart, image built from ../ledgerflow
	kind get clusters | grep -qx $(KIND_CLUSTER) || kind create cluster --config local/kind.yaml
	$(MAKE) kind-image
	kubectl create namespace ledgerflow --dry-run=client -o yaml | kubectl apply -f -
	@pw=$$(kubectl -n ledgerflow get secret postgres-local -o jsonpath='{.data.password}' 2>/dev/null | base64 -d || true); \
	if [ -z "$$pw" ]; then pw=$$(openssl rand -hex 16); fi; \
	kubectl -n ledgerflow create secret generic postgres-local --from-literal=password=$$pw \
	  --dry-run=client -o yaml | kubectl apply -f -; \
	kubectl -n ledgerflow create secret generic ledgerflow \
	  --from-literal=DATABASE_URL="postgres://ledgerflow:$$pw@postgres:5432/ledgerflow?sslmode=disable" \
	  --from-literal=WEBHOOK_SECRET=$$(openssl rand -hex 32) \
	  --dry-run=client -o yaml | kubectl apply -f -
	kubectl -n ledgerflow apply -f local/postgres.yaml
	kubectl -n ledgerflow rollout status deployment/postgres --timeout=120s
	helm upgrade --install ledgerflow $(CHART) -n ledgerflow -f local/values-kind.yaml --wait --timeout 5m
	@echo
	@echo "kubectl -n ledgerflow port-forward svc/ledgerflow 8080:80 && curl -s localhost:8080/readyz"

kind-image: ## Build ledgerflow from LEDGERFLOW_SRC and load it into kind as ledgerflow:dev
	docker build -t ledgerflow:dev $(LEDGERFLOW_SRC)
	kind load docker-image ledgerflow:dev --name $(KIND_CLUSTER)

kind-down: ## Delete the kind cluster
	kind delete cluster --name $(KIND_CLUSTER)

promote: ## Copy the image staging runs into gitops/envs/prod
	scripts/promote.sh staging prod
