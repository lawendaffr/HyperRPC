APP_NAME     := HyperRPC
VERSION      := 1.1.0
BUILD_DIR    := build
APP_BUNDLE   := $(BUILD_DIR)/$(APP_NAME).app
CONTENTS_DIR := $(APP_BUNDLE)/Contents
MACOS_DIR    := $(CONTENTS_DIR)/MacOS
RES_DIR      := $(CONTENTS_DIR)/Resources

CORE_SOURCES := \
	src/HyperRPC/Configuration/AppSettings.m \
	src/HyperRPC/Configuration/SettingsService.m \
	src/HyperRPC/Configuration/LaunchAgentManager.m \
	src/HyperRPC/Detection/ActiveAppActivity.m \
	src/HyperRPC/Detection/ProcessSnapshotService.m \
	src/HyperRPC/Detection/DaVinciResolveDetector.m \
	src/HyperRPC/Detection/WorldPainterDetector.m \
	src/HyperRPC/Detection/BibiscoProjectReader.m \
	src/HyperRPC/Detection/BibiscoAccessibilityReader.m \
	src/HyperRPC/Detection/BibiscoDetector.m \
	src/HyperRPC/Discord/DiscordModels.m \
	src/HyperRPC/Discord/DiscordIpcClient.m \
	src/HyperRPC/Services/PresenceOrchestrator.m

UI_SOURCES := \
	src/HyperRPC/UI/AppIconProvider.m \
	src/HyperRPC/UI/SettingsWindowController.m \
	src/HyperRPC/UI/MenuBarController.m \
	src/HyperRPC/main.m

ALL_SOURCES := $(CORE_SOURCES) $(UI_SOURCES)

COMMON_FLAGS := -fobjc-arc -O2 -Wall -Wextra -Werror -Wno-deprecated-declarations
FRAMEWORKS   := -framework Cocoa -framework Foundation -framework CoreGraphics -framework ApplicationServices

# Universal Binary targets:
# - Intel x86_64: macOS 10.12 Sierra and newer
# - Apple Silicon arm64: macOS 11.0 Big Sur and newer
X86_MIN_VER   := 10.12
ARM64_MIN_VER := 11.0

HOST_ARCH := $(shell uname -m)

.PHONY: all app test dmg clean

all: app

$(BUILD_DIR):
	@mkdir -p $(BUILD_DIR)

$(BUILD_DIR)/$(APP_NAME)-x86_64: $(ALL_SOURCES) | $(BUILD_DIR)
	@echo "Compiling x86_64 slice (macOS $(X86_MIN_VER)+)..."
	clang $(COMMON_FLAGS) -arch x86_64 -mmacosx-version-min=$(X86_MIN_VER) $(ALL_SOURCES) $(FRAMEWORKS) -o $@

$(BUILD_DIR)/$(APP_NAME)-arm64: $(ALL_SOURCES) | $(BUILD_DIR)
	@echo "Compiling arm64 slice (macOS $(ARM64_MIN_VER)+)..."
	clang $(COMMON_FLAGS) -arch arm64 -mmacosx-version-min=$(ARM64_MIN_VER) $(ALL_SOURCES) $(FRAMEWORKS) -o $@

app: $(BUILD_DIR)/$(APP_NAME)-x86_64 $(BUILD_DIR)/$(APP_NAME)-arm64 resources/Info.plist assets/icons/HyperRPC.icns
	@echo "Assembling Universal $(APP_BUNDLE)..."
	@rm -rf "$(APP_BUNDLE)"
	@mkdir -p "$(MACOS_DIR)" "$(RES_DIR)"
	lipo -create "$(BUILD_DIR)/$(APP_NAME)-x86_64" "$(BUILD_DIR)/$(APP_NAME)-arm64" -output "$(MACOS_DIR)/$(APP_NAME)"
	cp resources/Info.plist "$(CONTENTS_DIR)/Info.plist"
	cp assets/icons/HyperRPC.icns "$(RES_DIR)/HyperRPC.icns"
	cp assets/icons/hyperrpc.png "$(RES_DIR)/hyperrpc.png"
	cp assets/icons/menubar.png "$(RES_DIR)/menubar.png"
	cp assets/icons/menubar@2x.png "$(RES_DIR)/menubar@2x.png"
	codesign --force --deep --sign - "$(APP_BUNDLE)"
	@echo "Built $(APP_BUNDLE) successfully!"
	@lipo -info "$(MACOS_DIR)/$(APP_NAME)"

test: $(CORE_SOURCES) tests/HyperRPCTests.m | $(BUILD_DIR)
	@echo "Building and running unit tests ($(HOST_ARCH))..."
	clang $(COMMON_FLAGS) -arch $(HOST_ARCH) -mmacosx-version-min=$(if $(filter arm64,$(HOST_ARCH)),$(ARM64_MIN_VER),$(X86_MIN_VER)) $(CORE_SOURCES) tests/HyperRPCTests.m $(FRAMEWORKS) -o "$(BUILD_DIR)/HyperRPCTests"
	"$(BUILD_DIR)/HyperRPCTests"

dmg: app
	./installer/build-dmg.sh "$(VERSION)"

clean:
	rm -rf "$(BUILD_DIR)" installer/output
