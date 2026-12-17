# Build-from-source helpers. Signing is ad hoc ("sign to run locally"); nothing is notarized.
APP_NAME    := ModelPeek
BUILD_DIR   := build
APP         := $(BUILD_DIR)/Build/Products/Release/$(APP_NAME).app
APPEX       := Contents/PlugIns/ModelPeekPreview.appex
INSTALL_DIR := $(HOME)/Applications
JOBS        ?= 4
LSREGISTER  := /System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister

.PHONY: test build install uninstall clean

test:
	swift test

$(APP_NAME).xcodeproj: project.yml
	xcodegen generate --quiet

build: $(APP_NAME).xcodeproj
	xcodebuild -project $(APP_NAME).xcodeproj -scheme $(APP_NAME) -configuration Release \
		-derivedDataPath $(BUILD_DIR) -jobs $(JOBS) -quiet build
	test -d "$(APP)/$(APPEX)"
	codesign --verify --deep "$(APP)"

install: build
	mkdir -p "$(INSTALL_DIR)"
	rm -rf "$(INSTALL_DIR)/$(APP_NAME).app"
	cp -R "$(APP)" "$(INSTALL_DIR)/"
	# Xcode registers the copy in build/ too; drop it so Quick Look uses the installed one.
	-pluginkit -r "$(APP)/$(APPEX)"
	-$(LSREGISTER) -u "$(APP)"
	$(LSREGISTER) -f -R "$(INSTALL_DIR)/$(APP_NAME).app"
	pluginkit -a "$(INSTALL_DIR)/$(APP_NAME).app/$(APPEX)"
	open -g -j "$(INSTALL_DIR)/$(APP_NAME).app"
	qlmanage -r >/dev/null 2>&1
	qlmanage -r cache >/dev/null 2>&1

uninstall:
	-pluginkit -r "$(INSTALL_DIR)/$(APP_NAME).app/$(APPEX)"
	-osascript -e 'quit app "$(APP_NAME)"' >/dev/null 2>&1
	-$(LSREGISTER) -u "$(INSTALL_DIR)/$(APP_NAME).app"
	rm -rf "$(INSTALL_DIR)/$(APP_NAME).app"
	qlmanage -r >/dev/null 2>&1

clean:
	rm -rf $(BUILD_DIR) .build $(APP_NAME).xcodeproj
