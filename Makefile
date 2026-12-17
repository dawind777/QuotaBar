APP_NAME := QuotaBar
BIN_NAME := QuotaBar
BUNDLE_ID := com.local.quotabar
BUILD_DIR := build
APP_DIR := $(BUILD_DIR)/QuotaBar.app
MACOS_DIR := $(APP_DIR)/Contents/MacOS
RES_DIR := $(APP_DIR)/Contents/Resources
INSTALL_DIR := $(HOME)/Applications
SDK := $(shell xcrun --show-sdk-path)
MIN_OS := 12.0
ARCH := $(shell uname -m)
SOURCES := $(wildcard Sources/*.swift)
FRAMEWORKS := -framework AppKit -framework Foundation -framework Security -framework CryptoKit -framework WebKit

.PHONY: all app run install uninstall release clean

all: app

app: $(APP_DIR)/Contents/MacOS/$(BIN_NAME)

$(APP_DIR)/Contents/MacOS/$(BIN_NAME): $(SOURCES) Resources/Info.plist Resources/AppIcon.icns Resources/en.lproj/Localizable.strings Resources/zh-Hans.lproj/Localizable.strings $(wildcard Resources/Icons/*.svg)
	mkdir -p "$(MACOS_DIR)" "$(RES_DIR)"
	swiftc -O -sdk "$(SDK)" -target $(ARCH)-apple-macosx$(MIN_OS) \
		$(FRAMEWORKS) \
		-o "$(MACOS_DIR)/$(BIN_NAME)" $(SOURCES)
	cp Resources/Info.plist "$(APP_DIR)/Contents/Info.plist"
	cp Resources/AppIcon.icns "$(RES_DIR)/AppIcon.icns"
	cp Resources/refresh-icon.png "$(RES_DIR)/refresh-icon.png"
	rm -rf "$(RES_DIR)/Icons"
	mkdir -p "$(RES_DIR)/Icons"
	cp Resources/Icons/*.svg Resources/Icons/LICENSE.txt "$(RES_DIR)/Icons/"
	rm -rf "$(RES_DIR)/en.lproj" "$(RES_DIR)/zh-Hans.lproj"
	cp -R Resources/en.lproj "$(RES_DIR)/en.lproj"
	cp -R Resources/zh-Hans.lproj "$(RES_DIR)/zh-Hans.lproj"
	printf 'APPL????' > "$(APP_DIR)/Contents/PkgInfo"
	@echo "Built $(APP_DIR)"

run: app
	open "$(APP_DIR)"

install: app
	mkdir -p "$(INSTALL_DIR)"
	rm -rf "$(INSTALL_DIR)/$(APP_NAME).app"
	cp -R "$(APP_DIR)" "$(INSTALL_DIR)/$(APP_NAME).app"
	@echo "Installed to $(INSTALL_DIR)/$(APP_NAME).app"

uninstall:
	rm -rf "$(INSTALL_DIR)/$(APP_NAME).app"
	@echo "Removed $(INSTALL_DIR)/$(APP_NAME).app"

release: app
	rm -f "$(BUILD_DIR)/$(BIN_NAME).zip"
	ditto -c -k --sequesterRsrc --keepParent "$(APP_DIR)" "$(BUILD_DIR)/$(BIN_NAME).zip"
	@echo "Packaged $(BUILD_DIR)/$(BIN_NAME).zip"

clean:
	rm -rf "$(BUILD_DIR)"
