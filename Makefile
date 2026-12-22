PROJECT      := WinPath.xcodeproj
SCHEME       ?= WinPath-Direct
CONFIG       ?= Debug
DERIVED_DATA := .build/DerivedData
APP_PATH     := $(DERIVED_DATA)/Build/Products/$(CONFIG)/WinPath.app
CORE_PACKAGE := Packages/MacExplorerCore
INSTALL_DIR  ?= /Applications
ARCHIVE_PATH ?= .build/WinPath-AppStore.xcarchive
EXPORT_PATH  ?= .build/AppStoreExport
EXPORT_PLIST ?= Sources/Resources/ExportOptions-AppStore.plist

.DEFAULT_GOAL := help

.PHONY: help generate build build-release build-appstore archive-appstore export-appstore release-direct run open test install clean distclean

help: ## Show available targets
	@echo "WinPath Makefile"
	@echo ""
	@echo "Usage: make <target> [SCHEME=$(SCHEME)] [CONFIG=$(CONFIG)]"
	@echo ""
	@echo "Targets:"
	@awk 'BEGIN {FS = ":.*## "} /^[a-zA-Z0-9_-]+:.*## / {printf "  %-16s %s\n", $$1, $$2}' $(MAKEFILE_LIST)

$(PROJECT)/project.pbxproj: project.yml
	xcodegen generate

generate: ## Generate WinPath.xcodeproj from project.yml
	xcodegen generate

build: $(PROJECT)/project.pbxproj ## Build the app (default: SCHEME=WinPath-Direct CONFIG=Debug)
	xcodebuild \
		-project $(PROJECT) \
		-scheme $(SCHEME) \
		-configuration $(CONFIG) \
		-derivedDataPath $(DERIVED_DATA) \
		-skipPackagePluginValidation \
		build

build-release: ## Build Release configuration
	$(MAKE) build CONFIG=Release

build-appstore: ## Build the App Store sandboxed scheme
	$(MAKE) build SCHEME=WinPath-AppStore

archive-appstore: $(PROJECT)/project.pbxproj ## Archive universal Release build for Mac App Store
	rm -rf "$(ARCHIVE_PATH)"
	xcodebuild \
		-project $(PROJECT) \
		-scheme WinPath-AppStore \
		-configuration Release \
		-destination 'generic/platform=macOS' \
		-derivedDataPath $(DERIVED_DATA) \
		-archivePath "$(ARCHIVE_PATH)" \
		-skipPackagePluginValidation \
		-allowProvisioningUpdates \
		archive

export-appstore: archive-appstore ## Export Mac App Store .pkg from archive
	rm -rf "$(EXPORT_PATH)"
	xcodebuild \
		-exportArchive \
		-archivePath "$(ARCHIVE_PATH)" \
		-exportPath "$(EXPORT_PATH)" \
		-exportOptionsPlist "$(EXPORT_PLIST)" \
		-allowProvisioningUpdates

release-direct: ## Build Developer ID signed & notarized .dmg + Homebrew Cask (see docs/RELEASING.md)
	./scripts/release-direct.sh $(if $(VERSION),--version "$(VERSION)",) $(RELEASE_ARGS)

run: build ## Build and launch WinPath.app
	@pkill -x WinPath 2>/dev/null || true
	open "$(APP_PATH)"

open: $(PROJECT)/project.pbxproj ## Open the Xcode project
	open $(PROJECT)

test: ## Run MacExplorerCore unit tests
	swift test --package-path $(CORE_PACKAGE)

install: ## Build Release and install WinPath.app to INSTALL_DIR (/Applications)
	$(MAKE) build SCHEME=WinPath-Direct CONFIG=Release
	rm -rf "$(INSTALL_DIR)/WinPath.app"
	cp -R "$(DERIVED_DATA)/Build/Products/Release/WinPath.app" "$(INSTALL_DIR)/WinPath.app"
	@echo "Installed to $(INSTALL_DIR)/WinPath.app"

clean: ## Remove build artifacts and DerivedData
	rm -rf $(DERIVED_DATA)
	swift package --package-path $(CORE_PACKAGE) clean

distclean: clean ## Remove build artifacts and generated WinPath.xcodeproj
	rm -rf $(PROJECT)
