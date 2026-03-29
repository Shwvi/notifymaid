APP_NAME = NotifyMaid
BUNDLE_ID = dev.notifymaid.app
VERSION = 1.0.0

BUILD_DIR = build
APP_BUNDLE = $(BUILD_DIR)/$(APP_NAME).app
CONTENTS = $(APP_BUNDLE)/Contents
MACOS_DIR = $(CONTENTS)/MacOS
RESOURCES_DIR = $(CONTENTS)/Resources

SOURCES = $(wildcard Sources/*.swift)
SWIFT_FLAGS = -O -whole-module-optimization

# Code signing identity (change to your Developer ID for distribution)
SIGNING_IDENTITY ?= -

.PHONY: all clean build run dmg install

all: build

build: $(APP_BUNDLE)

$(APP_BUNDLE): $(SOURCES)
	@echo "Building $(APP_NAME)..."
	@mkdir -p $(MACOS_DIR) $(RESOURCES_DIR)
	@swiftc $(SWIFT_FLAGS) \
		-o $(MACOS_DIR)/$(APP_NAME) \
		-import-objc-header /dev/null \
		-framework Cocoa \
		-framework UserNotifications \
		-framework Network \
		$(SOURCES)
	@cp Resources/Info.plist $(CONTENTS)/Info.plist
	@if [ -f Resources/AppIcon.icns ]; then cp Resources/AppIcon.icns $(RESOURCES_DIR)/; fi
	@codesign --force --sign $(SIGNING_IDENTITY) \
		--entitlements NotifyAI.entitlements \
		$(APP_BUNDLE)
	@echo "Built: $(APP_BUNDLE)"

run: build
	@open $(APP_BUNDLE)

clean:
	@rm -rf $(BUILD_DIR)
	@echo "Cleaned."

install: build
	@cp -R $(APP_BUNDLE) /Applications/
	@echo "Installed to /Applications/$(APP_NAME).app"

dmg: build
	@echo "Creating DMG..."
	@mkdir -p $(BUILD_DIR)/dmg
	@cp -R $(APP_BUNDLE) $(BUILD_DIR)/dmg/
	@ln -sf /Applications $(BUILD_DIR)/dmg/Applications
	@hdiutil create -volname "$(APP_NAME)" \
		-srcfolder $(BUILD_DIR)/dmg \
		-ov -format UDZO \
		$(BUILD_DIR)/$(APP_NAME)-$(VERSION).dmg
	@rm -rf $(BUILD_DIR)/dmg
	@echo "Created: $(BUILD_DIR)/$(APP_NAME)-$(VERSION).dmg"

notarize: dmg
	@echo "Submitting for notarization..."
	@xcrun notarytool submit $(BUILD_DIR)/$(APP_NAME)-$(VERSION).dmg \
		--keychain-profile "notarytool-profile" \
		--wait
	@xcrun stapler staple $(BUILD_DIR)/$(APP_NAME)-$(VERSION).dmg
	@echo "Notarization complete."
