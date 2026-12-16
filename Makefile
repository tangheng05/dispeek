APP := build/Dispeek.app
ICON := build/AppIcon.icns
BUILD := swift build -c release --arch arm64
BIN = $(shell $(BUILD) --show-bin-path)
# A stable certificate keeps permissions across updates; "-" signs ad hoc.
SIGN_IDENTITY ?= -

.PHONY: app install release snapshots energy test clean

app: $(ICON)
	$(BUILD)
	rm -rf $(APP)
	mkdir -p $(APP)/Contents/MacOS $(APP)/Contents/Resources
	cp $(BIN)/DispeekApp $(APP)/Contents/MacOS/
	cp Resources/Info.plist $(APP)/Contents/
	cp $(ICON) $(APP)/Contents/Resources/
	codesign --force --sign "$(SIGN_IDENTITY)" $(APP)

$(ICON): scripts/make-icon.swift
	rm -rf build/AppIcon.iconset
	swift scripts/make-icon.swift build/AppIcon.iconset
	iconutil -c icns build/AppIcon.iconset -o $(ICON)

install: app
	-pkill -x DispeekApp
	rm -rf /Applications/Dispeek.app
	cp -R $(APP) /Applications/
	open /Applications/Dispeek.app

release: app
	cd build && rm -f Dispeek.zip && ditto -c -k --keepParent Dispeek.app Dispeek.zip
	cd build && LC_ALL=C shasum -a 256 Dispeek.zip > Dispeek.zip.sha256

# Renders the popover and panels with sample data, without touching the real display.
snapshots: $(ICON)
	swift build
	.build/debug/DispeekApp --snapshots build/snapshots
	cp build/AppIcon.iconset/icon_512x512.png build/snapshots/icon.png

energy: app
	scripts/energy-check.sh $(APP)

test:
	swift test

clean:
	rm -rf .build build
