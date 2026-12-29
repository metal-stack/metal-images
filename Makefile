.ONESHELL:
SHA := $(shell git rev-parse --short=8 HEAD)
GITVERSION := $(shell git describe --long --all)
BUILDDATE := $(shell date -Iseconds)
VERSION := $(or ${VERSION},$(shell git describe --tags --exact-match 2> /dev/null || git symbolic-ref -q --short HEAD || git rev-parse --short HEAD))

LINKMODE := -extldflags=-static \
		 -X 'github.com/metal-stack/v.Version=$(VERSION)' \
		 -X 'github.com/metal-stack/v.Revision=$(GITVERSION)' \
		 -X 'github.com/metal-stack/v.GitSHA1=$(SHA)' \
		 -X 'github.com/metal-stack/v.BuildDate=$(BUILDDATE)'


all: clean test

.PHONY: clean
clean:
	rm -rf test/rootfs
	rm -f test/disk.raw
	rm -f test/initramfs
	rm -f test/metal-kernel
	rm -f test/os-kernel
	rm -f test/os-installer
	rm -rf images
	rm -rf bin

.PHONY: test
test:
	GO_ENV=testing go test -race -cover ./...

# the base images (debian, ubuntu, almalinux) are always built without cache to get the latest packages.
# nvidia, firewall and capms reuse the last build of their base image, run e.g. "make ubuntu firewall" to refresh it.
.PHONY: debian
debian: test
	mkdir -p "images/debian/13"
	OS_NAME=debian OUTPUT_FOLDER="" SEMVER_MAJOR_MINOR=13 docker buildx bake --set debian.no-cache=true debian
	OS_NAME=debian OUTPUT_FOLDER="" CIS_VERSION=v4.1-4 SEMVER_MAJOR_MINOR=13 ./test.sh

.PHONY: nvidia
nvidia:
	mkdir -p "images/nvidia/13"
	OS_NAME=nvidia OUTPUT_FOLDER="" SEMVER_MAJOR_MINOR=13 docker buildx bake debian-nvidia

.PHONY: ubuntu
ubuntu: test
	mkdir -p "images/ubuntu/26.04"
	OS_NAME=ubuntu OUTPUT_FOLDER="" SEMVER_MAJOR_MINOR=26.04 docker buildx bake --set ubuntu.no-cache=true ubuntu
	OS_NAME=ubuntu OUTPUT_FOLDER="" SEMVER_MAJOR_MINOR=26.04 ./test.sh

.PHONY: capms
capms: test ubuntu
	KUBE_VERSION=1.32.9 \
	KUBE_APT_BRANCH=v1.32 \
	SEMVER_MAJOR_MINOR=1.32.9 \
	docker buildx bake ubuntu-capms
	OS_NAME=capms-ubuntu OUTPUT_FOLDER="" SEMVER_MAJOR_MINOR=1.32.9 ./test.sh

.PHONY: firewall
firewall: test
	mkdir -p "images/firewall/3.0-ubuntu"
	OS_NAME=firewall OUTPUT_FOLDER="" SEMVER_MAJOR_MINOR=3.0-ubuntu docker buildx bake ubuntu-firewall
	OS_NAME=firewall OUTPUT_FOLDER="" SEMVER_MAJOR_MINOR=3.0-ubuntu ./test.sh

.PHONY: almalinux
almalinux: test
	mkdir -p "images/almalinux/10"
	OS_NAME=almalinux OUTPUT_FOLDER="" SEMVER_MAJOR_MINOR=10 docker buildx bake --set almalinux.no-cache=true almalinux
	OS_NAME=almalinux OUTPUT_FOLDER="" SEMVER_MAJOR_MINOR=10 ./test.sh
