# PROJECT_VERSION is the canonical version for all KMM images and binaries.
# It must carry a v-prefix (e.g. v1.5.2). Run hack/bump-version.sh to update.
PROJECT_VERSION ?= v1.5.2

# VERSION is the bare semver without v-prefix required by operator-sdk bundle generation.
# Always derived from PROJECT_VERSION; do not set it directly.
VERSION := $(patsubst v%,%,$(PROJECT_VERSION))

# CHANNELS define the bundle channels used in the bundle.
# Add a new line here if you would like to change its default config. (E.g CHANNELS = "candidate,fast,stable")
# To re-generate a bundle for other specific channels without changing the standard setup, you can:
# - use the CHANNELS as arg of the bundle target (e.g make bundle CHANNELS=candidate,fast,stable)
# - use environment variables to overwrite this value (e.g export CHANNELS="candidate,fast,stable")
ifneq ($(origin CHANNELS), undefined)
BUNDLE_CHANNELS := --channels=$(CHANNELS)
endif

# DEFAULT_CHANNEL defines the default channel used in the bundle.
# Add a new line here if you would like to change its default config. (E.g DEFAULT_CHANNEL = "stable")
# To re-generate a bundle for any other default channel without changing the default setup, you can:
# - use the DEFAULT_CHANNEL as arg of the bundle target (e.g make bundle DEFAULT_CHANNEL=stable)
# - use environment variables to overwrite this value (e.g export DEFAULT_CHANNEL="stable")
ifneq ($(origin DEFAULT_CHANNEL), undefined)
BUNDLE_DEFAULT_CHANNEL := --default-channel=$(DEFAULT_CHANNEL)
endif
BUNDLE_METADATA_OPTS ?= $(BUNDLE_CHANNELS) $(BUNDLE_DEFAULT_CHANNEL)

# IMAGE_TAG_BASE defines the docker.io namespace and part of the image name for remote images.
# This variable is used to construct full image tags for bundle and catalog images.
#
# For example, running 'make bundle-build bundle-push catalog-build catalog-push' will build and push both
# gcr.io/k8s-staging-kmm/kernel-module-management-bundle:$VERSION and gcr.io/k8s-staging-kmm/kernel-module-management-catalog:$VERSION.
IMAGE_TAG_BASE ?= docker.io/rocm/kernel-module-management-operator

# This is the default tag of all images made by this Makefile.
IMAGE_TAG ?= dev

SIGNER_IMAGE_TAG_BASE ?= docker.io/rocm/kernel-module-management-signimage
SIGNER_IMG ?= $(SIGNER_IMAGE_TAG_BASE):$(IMAGE_TAG)

WEBHOOK_IMAGE_TAG_BASE ?= docker.io/rocm/kernel-module-management-webhook-server
WEBHOOK_IMG ?= $(WEBHOOK_IMAGE_TAG_BASE):$(IMAGE_TAG)

WORKER_IMAGE_TAG_BASE ?= docker.io/rocm/kernel-module-management-worker
WORKER_IMG ?= $(WORKER_IMAGE_TAG_BASE):$(IMAGE_TAG)

# CICD test image
TEST_CONTAINER_URL ?= docker.io/rocm/kernel-module-management-operator
TEST_CONTAINER_VERSION ?=1.1

# BUNDLE_IMG defines the image:tag used for the bundle.
# You can use it as an arg. (E.g make bundle-build BUNDLE_IMG=<some-registry>/<project-name-bundle>:<tag>)
BUNDLE_IMG ?= $(IMAGE_TAG_BASE)-bundle:v$(VERSION)

# BUNDLE_GEN_FLAGS are the flags passed to the operator-sdk generate bundle command
BUNDLE_GEN_FLAGS ?= -q --overwrite --version $(VERSION) $(BUNDLE_METADATA_OPTS)

# USE_IMAGE_DIGESTS defines if images are resolved via tags or digests
# You can enable this value if you would like to use SHA Based Digests
# To enable set flag to true
USE_IMAGE_DIGESTS ?= false
ifeq ($(USE_IMAGE_DIGESTS), true)
	BUNDLE_GEN_FLAGS += --use-image-digests
endif

# Image URL to use all building/pushing image targets
IMG ?= $(IMAGE_TAG_BASE):$(IMAGE_TAG)
HUB_IMG ?= $(IMAGE_TAG_BASE)-hub:$(IMAGE_TAG)

# Get the currently used golang install path (in GOPATH/bin, unless GOBIN is set)
ifeq (,$(shell go env GOBIN))
GOBIN=$(shell go env GOPATH)/bin
else
GOBIN=$(shell go env GOBIN)
endif

# Setting SHELL to bash allows bash commands to be executed by recipes.
# This is a requirement for 'setup-envtest.sh' in the test target.
# Options are set to exit when a recipe line exits non-zero or a piped command fails.
SHELL = /usr/bin/env bash -o pipefail
.SHELLFLAGS = -ec

.PHONY: all
all: generate manager manager-hub manifests

##@ General

# The help target prints out all targets with their descriptions organized
# beneath their categories. The categories are represented by '##@' and the
# target descriptions by '##'. The awk commands is responsible for reading the
# entire set of makefiles included in this invocation, looking for lines of the
# file as xyz: ## something, and then pretty-format the target and help. Then,
# if there's a line with ##@ something, that gets pretty-printed as a category.
# More info on the usage of ANSI control characters for terminal formatting:
# https://en.wikipedia.org/wiki/ANSI_escape_code#SGR_parameters
# More info on the awk command:
# http://linuxcommand.org/lc3_adv_awk.php

.PHONY: help
help: ## Display this help.
	@awk 'BEGIN {FS = ":.*##"; printf "\nUsage:\n  make \033[36m<target>\033[0m\n"} /^[a-zA-Z_0-9-]+:.*?##/ { printf "  \033[36m%-15s\033[0m %s\n", $$1, $$2 } /^##@/ { printf "\n\033[1m%s\033[0m\n", substr($$0, 5) } ' $(MAKEFILE_LIST)

##@ Development

.PHONY: manifests
manifests: controller-gen ## Generate WebhookConfiguration, ClusterRole and CustomResourceDefinition objects.
	$(CONTROLLER_GEN) crd paths="./api/..." output:crd:artifacts:config=config/crd/bases
	$(CONTROLLER_GEN) webhook paths="./internal/webhook" output:webhook:artifacts:config=config/webhook
	$(CONTROLLER_GEN) rbac:roleName=manager-role paths="./internal/controllers" output:rbac:artifacts:config=config/rbac
	# Hub
	$(CONTROLLER_GEN) crd paths="./api-hub/..." output:crd:artifacts:config=config/crd-hub/bases
	$(CONTROLLER_GEN) webhook paths="./internal/webhook/hub" output:webhook:artifacts:config=config/webhook-hub
	$(CONTROLLER_GEN) rbac:roleName=manager-role paths="./internal/controllers/hub" output:rbac:artifacts:config=config/rbac-hub

.PHONY: generate
generate: controller-gen mockgen ## Generate code containing DeepCopy, DeepCopyInto, and DeepCopyObject method implementations.
	$(CONTROLLER_GEN) object:headerFile="hack/boilerplate.go.txt" paths="./..."
	go generate ./...

.PHONY: fmt
fmt: ## Run go fmt against code.
	go fmt ./...

.PHONY: vet
vet: ## Run go vet against code.
	go vet ./...

TEST ?= ./...

.PHONY: unit-test
unit-test: vet ## Run tests.
	go test $(TEST) -coverprofile cover.out

.PHONY: lint
lint: golangci-lint ## Run golangci-lint against code.
	@if [ `gofmt -l . | wc -l` -ne 0 ]; then \
		echo There are some malformed files, please make sure to run \'make fmt\'; \
		exit 1; \
	fi
	$(GOLANGCI_LINT) run -v --timeout 10m

##@ Verification

.PHONY: verify-go-versions
verify-go-versions: ## Check every Dockerfile's golang base image matches go.mod.
	./hack/verify-go-versions

##@ Build

manager: $(shell find -name "*.go") go.mod go.sum  ## Build manager binary.
	go build -mod=mod -o $@ ./cmd/manager

manager-hub: $(shell find -name "*.go") go.mod go.sum  ## Build manager-hub binary.
	go build -mod=mod -o $@ ./cmd/manager-hub

webhook-server: $(shell find -name "*.go") go.mod go.sum  ## Build webhook-server binary.
	go build -mod=mod -ldflags="-X main.Version=$(PROJECT_VERSION)" -o $@ ./cmd/webhook-server

worker: $(shell find -name "*.go") go.mod go.sum  ## Build worker binary.
	go build -mod=mod -ldflags="-X main.Version=$(PROJECT_VERSION)" -o $@ ./cmd/worker

.PHONY: run
run: manifests generate fmt vet ## Run a controller from your host.
	go run ./main.go

.PHONY: docker-build
docker-build: ## Build docker image with the manager.
	docker build -t $(IMG) --build-arg TARGET=manager --label HOURLY_TAG=$(PROJECT_VERSION) .

# A Go version bump touches every Dockerfile, but `docker-build` compiles only
# the manager. This builds the full product image set so a bump that breaks the
# webhook, worker or signer image is caught before it ships.
.PHONY: docker-build-all
docker-build-all: docker-build webhookimage-build workerimage-build signimage-build ## Build all product container images.

.PHONY: docker-save
docker-save:
	docker save $(IMG) | gzip > kernel-module-management-operator-$(IMAGE_TAG).tar.gz

.PHONY: docker-build-hub
docker-build-hub: ## Build docker image with the hub manager.
	docker build -t $(HUB_IMG) --build-arg TARGET=manager-hub --label HOURLY_TAG=$(PROJECT_VERSION) .

.PHONY: docker-push
docker-push: ## Push docker image with the manager.
	docker push $(IMG)

.PHONY: docker-push-hub
docker-push-hub: ## Push docker image with the hub manager.
	docker push $(HUB_IMG)

##@ Deployment

ifndef ignore-not-found
  ignore-not-found = false
endif

KUSTOMIZE_CONFIG_CRD ?= config/crd

.PHONY: install
install: manifests ## Install CRDs into the K8s cluster specified in ~/.kube/config.
	kubectl apply -k $(KUSTOMIZE_CONFIG_CRD)

.PHONY: uninstall
uninstall: manifests ## Uninstall CRDs from the K8s cluster specified in ~/.kube/config. Call with ignore-not-found=true to ignore resource not found errors during deletion.
	kubectl delete -k $(KUSTOMIZE_CONFIG_CRD) --ignore-not-found=$(ignore-not-found)

KUSTOMIZE_CONFIG_CERT_MANAGER ?= https://github.com/cert-manager/cert-manager/releases/download/v1.11.0/cert-manager.yaml

.PHONY: deploy-cert-manager
deploy-cert-manager:
	kubectl apply -f $(KUSTOMIZE_CONFIG_CERT_MANAGER)
	kubectl -n cert-manager wait --timeout=2m --for=condition=Available deployment \
		cert-manager \
		cert-manager-cainjector \
		cert-manager-webhook

.PHONY: undeploy-cert-manager
undeploy-cert-manager:
	kubectl delete -f $(KUSTOMIZE_CONFIG_CERT_MANAGER) --ignore-not-found=$(ignore-not-found)

KUSTOMIZE_CONFIG_DEFAULT ?= config/default
KUSTOMIZE_CONFIG_HUB_DEFAULT ?= config/default-hub

.PHONY: deploy
deploy: deploy-cert-manager manifests kustomize ## Deploy controller to the K8s cluster specified in ~/.kube/config.
	cd config/manager && $(KUSTOMIZE) edit set image controller=$(IMG) worker=$(WORKER_IMG)
	cd config/manager-base && $(KUSTOMIZE) edit set image signer=$(SIGNER_IMG)
	cd config/webhook-server && $(KUSTOMIZE) edit set image webhook-server=$(WEBHOOK_IMG)
	kubectl apply -k $(KUSTOMIZE_CONFIG_DEFAULT)

.PHONY: deploy-hub
deploy-hub: deploy-cert-manager manifests kustomize ## Deploy controller to the K8s cluster specified in ~/.kube/config.
	cd config/manager-hub && $(KUSTOMIZE) edit set image controller=$(HUB_IMG)
	cd config/manager-base && $(KUSTOMIZE) edit set image signer=$(SIGNER_IMG)
	cd config/webhook-server && $(KUSTOMIZE) edit set image webhook-server=$(WEBHOOK_IMG)
	kubectl apply -k $(KUSTOMIZE_CONFIG_HUB_DEFAULT)

.PHONY: undeploy-kmm
undeploy-kmm: kustomize
	kubectl delete -k $(KUSTOMIZE_CONFIG_DEFAULT) --ignore-not-found=$(ignore-not-found)

.PHONY: undeploy-kmm-hub
undeploy-kmm-hub: kustomize
	kubectl delete -k $(KUSTOMIZE_CONFIG_HUB_DEFAULT) --ignore-not-found=$(ignore-not-found)

.PHONY: undeploy
undeploy: undeploy-kmm undeploy-cert-manager ## Undeploy controller from the K8s cluster specified in ~/.kube/config. Call with ignore-not-found=true to ignore resource not found errors during deletion.

.PHONY: undeploy-hub
undeploy-hub: undeploy-kmm-hub undeploy-cert-manager ## Undeploy controller from the K8s cluster specified in ~/.kube/config. Call with ignore-not-found=true to ignore resource not found errors during deletion.

CONTROLLER_GEN = $(shell pwd)/bin/controller-gen
.PHONY: controller-gen
controller-gen: ## Download controller-gen locally if necessary.
	$(call go-get-tool,$(CONTROLLER_GEN),sigs.k8s.io/controller-tools/cmd/controller-gen@v0.16.1)

GOLANGCI_LINT = $(shell pwd)/bin/golangci-lint
.PHONY: golangci-lint
golangci-lint: ## Download golangci-lint locally if necessary.
	$(call go-get-tool,$(GOLANGCI_LINT),github.com/golangci/golangci-lint/cmd/golangci-lint@v1.55.2)

.PHONY: mockgen
mockgen: ## Install mockgen locally.
	go install go.uber.org/mock/mockgen@v0.3.0

KUSTOMIZE = $(shell pwd)/bin/kustomize
.PHONY: kustomize
kustomize: ## Download kustomize locally if necessary.
	@if [ ! -f ${KUSTOMIZE} ]; then \
		BINDIR=$(shell pwd)/bin ./hack/download-kustomize; \
	fi

# go-get-tool will 'go install' any package $2 and install it to $1.
PROJECT_DIR := $(shell dirname $(abspath $(lastword $(MAKEFILE_LIST))))
define go-get-tool
@[ -f $(1) ] || { \
set -e ;\
echo "Downloading $(2)" ;\
GOBIN=$(PROJECT_DIR)/bin go install $(2) ;\
}
endef

OPERATOR_SDK = $(shell pwd)/bin/operator-sdk
.PHONY: operator-sdk
operator-sdk:
	@if [ ! -f ${OPERATOR_SDK} ]; then \
		set -e ;\
		echo "Downloading ${OPERATOR_SDK}"; \
		mkdir -p $(dir ${OPERATOR_SDK}) ;\
		curl -Lo ${OPERATOR_SDK} 'https://github.com/operator-framework/operator-sdk/releases/download/v1.32.0/operator-sdk_linux_amd64'; \
		chmod +x ${OPERATOR_SDK}; \
	fi

.PHONY: bundle
bundle: operator-sdk manifests kustomize ## Generate bundle manifests and metadata, then validate generated files.
	rm -fr ./bundle
	${OPERATOR_SDK} generate kustomize manifests --apis-dir api
	cd config/manager && $(KUSTOMIZE) edit set image controller=$(IMG) worker=$(WORKER_IMG)
	cd config/manager-base && $(KUSTOMIZE) edit set image signer=$(SIGNER_IMG)
	cd config/webhook-server && $(KUSTOMIZE) edit set image webhook-server=$(WEBHOOK_IMG)
	kubectl kustomize config/manifests | ${OPERATOR_SDK} generate bundle $(BUNDLE_GEN_FLAGS)
	${OPERATOR_SDK} bundle validate ./bundle

.PHONY: bundle-hub
bundle-hub: operator-sdk manifests kustomize ## Generate bundle manifests and metadata, then validate generated files.
	rm -fr ./bundle
	${OPERATOR_SDK} generate kustomize manifests \
		--apis-dir api-hub \
		--output-dir config/manifests-hub \
		--package kernel-module-management-hub \
		--input-dir config/manifests-hub
	cd config/manager-hub && $(KUSTOMIZE) edit set image controller=$(HUB_IMG)
	cd config/manager-base && $(KUSTOMIZE) edit set image signer=$(SIGNER_IMG)
	cd config/webhook-server && $(KUSTOMIZE) edit set image webhook-server=$(WEBHOOK_IMG)
	kubectl kustomize config/manifests-hub | ${OPERATOR_SDK} generate bundle --package kernel-module-management-hub $(BUNDLE_GEN_FLAGS)
	${OPERATOR_SDK} bundle validate ./bundle

.PHONY: bundle-build
bundle-build: ## Build the bundle image.
	docker build -f bundle.Dockerfile -t $(BUNDLE_IMG) --label HOURLY_TAG=$(VERSION) .

.PHONY: bundle-push
bundle-push: ## Push the bundle image.
	$(MAKE) docker-push IMG=$(BUNDLE_IMG)

.PHONY: opm
OPM = ./bin/opm
opm: ## Download opm locally if necessary.
ifeq (,$(wildcard $(OPM)))
ifeq (,$(shell which opm 2>/dev/null))
	@{ \
	set -e ;\
	mkdir -p $(dir $(OPM)) ;\
	OS=$(shell go env GOOS) && ARCH=$(shell go env GOARCH) && \
	curl -sSLo $(OPM) https://github.com/operator-framework/operator-registry/releases/download/v1.31.0/$${OS}-$${ARCH}-opm ;\
	chmod +x $(OPM) ;\
	}
else
OPM = $(shell which opm)
endif
endif

# A comma-separated list of bundle images (e.g. make catalog-build BUNDLE_IMGS=example.com/operator-bundle:v0.1.0,example.com/operator-bundle:v0.2.0).
# These images MUST exist in a registry and be pull-able.
BUNDLE_IMGS ?= $(BUNDLE_IMG)

# The image tag given to the resulting catalog image (e.g. make catalog-build CATALOG_IMG=example.com/operator-catalog:v0.2.0).
CATALOG_IMG ?= $(IMAGE_TAG_BASE)-catalog:v$(VERSION)

# Set CATALOG_BASE_IMG to an existing catalog image tag to add $BUNDLE_IMGS to that image.
ifneq ($(origin CATALOG_BASE_IMG), undefined)
FROM_INDEX_OPT := --from-index $(CATALOG_BASE_IMG)
endif

# Build a catalog image by adding bundle images to an empty catalog using the operator package manager tool, 'opm'.
# This recipe invokes 'opm' in 'semver' bundle add mode. For more information on add modes, see:
# https://github.com/operator-framework/community-operators/blob/7f1438c/docs/packaging-operator.md#updating-your-existing-operator
.PHONY: catalog-build
catalog-build: opm ## Build a catalog image.
	$(OPM) index add --container-tool docker --mode semver --tag $(CATALOG_IMG) --bundles $(BUNDLE_IMGS) $(FROM_INDEX_OPT)

# Push the catalog image.
.PHONY: catalog-push
catalog-push: ## Push a catalog image.
	$(MAKE) docker-push IMG=$(CATALOG_IMG)

.PHONY: signimage-build
signimage-build: ## Build docker image with the signer.
	docker build -f Dockerfile.signimage -t $(SIGNER_IMG) --label HOURLY_TAG=$(PROJECT_VERSION) .

.PHONY: signimage-push 
signimage-push: ## Push docker image with the signer.
	docker push $(SIGNER_IMG)

.PHONY: signimage-save
signimage-save:
	docker save $(SIGNER_IMG) | gzip > kernel-module-management-signimage-$(IMAGE_TAG).tar.gz

.PHONY: webhookimage-build
webhookimage-build: ## Build docker image for the webhook server.
	docker build -f Dockerfile.webhook -t $(WEBHOOK_IMG) --build-arg PROJECT_VERSION=$(PROJECT_VERSION) --label HOURLY_TAG=$(PROJECT_VERSION) .

.PHONY: webhookimage-push
webhookimage-push: ## Push docker image for the webhook server.
	docker push $(WEBHOOK_IMG)

.PHONY: webhookimage-save
webhookimage-save: ## Save docker image for the webhook server.
	docker save $(WEBHOOK_IMG) | gzip > kernel-module-management-webhook-server-$(IMAGE_TAG).tar.gz

.PHONY: workerimage-build
workerimage-build: ## Build docker image for worker app.
	docker build -f Dockerfile.worker -t $(WORKER_IMG) --build-arg PROJECT_VERSION=$(PROJECT_VERSION) --label HOURLY_TAG=$(PROJECT_VERSION) .

.PHONY: workerimage-push 
workerimage-push: ## Push docker image for worker app.
	docker push $(WORKER_IMG)

.PHONY: workerimage-save
workerimage-save: ## Save docker image for the worker.
	docker save $(WORKER_IMG) | gzip > kernel-module-management-worker-$(IMAGE_TAG).tar.gz

operatorhub-release:
	IMG=$(IMG) HUB_IMG=$(HUB_IMG) WORKER_IMG=$(WORKER_IMG) SIGNER_IMG=$(SIGNER_IMG) VERSION=$(VERSION) ./hack/release-operatorhub

docker/install_box:
	@if [ ! -x /usr/local/bin/box ]; then echo "Installing box, sudo is required"; curl -sSL pm.test.pensando.io/tools/box-builder/install.sh | sudo bash; fi

docker/build-test-container: docker/install_box
	BOX_INCLUDE_ENV="FLATTEN" FLATTEN=1 box -n -t '${TEST_CONTAINER_URL}:${TEST_CONTAINER_VERSION}' box-deps.rb

docker/release-test-container:
	docker push '${TEST_CONTAINER_URL}:${TEST_CONTAINER_VERSION}'

include docs.mk

