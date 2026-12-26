PYTHON ?= python3
HOST ?= root@10.0.0.1
DISTINFO ?= distinfo.json
CACHE_DIR ?= cache
BUILD_DIR ?= build/unifi
STAGE_DIR ?= stage
DIST_DIR ?= dist
PKG_FORMAT ?= tzst

VERSION := $(shell $(PYTHON) scripts/resolve_and_extract.py print-version --distinfo $(DISTINFO))
PKG_NAME := os-unifi-cwmoriarty
PKG_FILE := $(DIST_DIR)/$(PKG_NAME)-$(VERSION).pkg

.PHONY: all test fetch extract stage package package-remote verify-remote deploy deploy-fast update-distinfo clean

all: package

test:
	$(PYTHON) -m unittest discover -s tests -v
	@if command -v php >/dev/null 2>&1; then \
		find src -name '*.php' -o -name '*.inc' | xargs -n 1 php -l && \
		php tests/test_unifi_inc.php; \
	else \
		echo "Running PHP lint and cron tests on $(HOST)..."; \
		COPYFILE_DISABLE=1 tar --no-xattrs --no-mac-metadata -cf - rc.d src tests | \
			ssh -o BatchMode=yes -o ConnectTimeout=5 $(HOST) '/bin/sh -c "rm -rf /var/tmp/os-unifi-test && mkdir -p /var/tmp/os-unifi-test && tar -C /var/tmp/os-unifi-test --no-xattrs -xf - && /bin/sh -n /var/tmp/os-unifi-test/rc.d/unifi && find /var/tmp/os-unifi-test/src -name \*.php -o -name \*.inc | xargs -n 1 /usr/local/bin/php -l && /usr/local/bin/php /var/tmp/os-unifi-test/tests/test_unifi_inc.php && rm -rf /var/tmp/os-unifi-test"'; \
	fi

update-distinfo:
	$(PYTHON) scripts/resolve_and_extract.py update-distinfo --distinfo $(DISTINFO)

fetch:
	$(PYTHON) scripts/resolve_and_extract.py fetch --distinfo $(DISTINFO) --cache-dir $(CACHE_DIR)

extract:
	$(PYTHON) scripts/resolve_and_extract.py extract --distinfo $(DISTINFO) --cache-dir $(CACHE_DIR) --out-dir $(BUILD_DIR) $(if $(UOS_INSTALLER),--installer $(UOS_INSTALLER),)

stage: extract
	/bin/sh scripts/stage_tree.sh --repo-root "$(CURDIR)" --unifi-build "$(BUILD_DIR)" --stage-dir "$(STAGE_DIR)" --version "$(VERSION)"

package: stage
	mkdir -p "$(DIST_DIR)"
	pkg create -f "$(PKG_FORMAT)" -m "$(STAGE_DIR)" -r "$(STAGE_DIR)" -p "$(STAGE_DIR)/plist" -o "$(DIST_DIR)"

package-remote: stage
	mkdir -p "$(DIST_DIR)"
	@echo "==> Creating FreeBSD package $(PKG_NAME)-$(VERSION).pkg via $(HOST)..."
	ssh -o BatchMode=yes $(HOST) '/bin/sh -c "rm -rf /var/tmp/os-unifi-pkgbuild && mkdir -p /var/tmp/os-unifi-pkgbuild/stage /var/tmp/os-unifi-pkgbuild/dist"'
	COPYFILE_DISABLE=1 tar --no-xattrs --no-mac-metadata -C "$(STAGE_DIR)" -cf - . | \
		ssh -o BatchMode=yes $(HOST) '/bin/sh -c "tar -C /var/tmp/os-unifi-pkgbuild/stage --no-xattrs -xf - && pkg create -f $(PKG_FORMAT) -m /var/tmp/os-unifi-pkgbuild/stage -r /var/tmp/os-unifi-pkgbuild/stage -p /var/tmp/os-unifi-pkgbuild/stage/plist -o /var/tmp/os-unifi-pkgbuild/dist && pkg info -d -C -F /var/tmp/os-unifi-pkgbuild/dist/$(PKG_NAME)-$(VERSION).pkg"'
	scp -q "$(HOST):/var/tmp/os-unifi-pkgbuild/dist/$(PKG_NAME)-$(VERSION).pkg" "$(PKG_FILE)"
	ssh -o BatchMode=yes $(HOST) '/bin/sh -c "rm -rf /var/tmp/os-unifi-pkgbuild"'
	@ls -lh "$(PKG_FILE)"

verify-remote: extract
	/bin/sh scripts/remote_verify.sh "$(HOST)"

deploy:
	/bin/sh scripts/remote_deploy.sh "$(HOST)"

deploy-fast:
	@echo "==> Streaming source (~100 KB) and building/installing directly on $(HOST)..."
	ssh -o BatchMode=yes $(HOST) '/bin/sh -c "rm -rf /var/tmp/os-unifi-fast && mkdir -p /var/tmp/os-unifi-fast"'
	COPYFILE_DISABLE=1 tar --no-xattrs --no-mac-metadata -cf - distinfo.json install.sh pkg-descr rc.d scripts src | \
		ssh -o BatchMode=yes $(HOST) '/bin/sh -c "tar -C /var/tmp/os-unifi-fast --no-xattrs -xf - && /bin/sh /var/tmp/os-unifi-fast/install.sh --src /var/tmp/os-unifi-fast && rm -rf /var/tmp/os-unifi-fast"'

clean:
	rm -rf "$(BUILD_DIR)" "$(STAGE_DIR)" "$(DIST_DIR)"
