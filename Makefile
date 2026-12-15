APP := build/Dispeek.app
BUILD := swift build -c release --arch arm64
BIN = $(shell $(BUILD) --show-bin-path)
# A stable certificate keeps permissions across updates; "-" signs ad hoc.
SIGN_IDENTITY ?= -

.PHONY: app install release snapshots energy test clean

app:
	$(BUILD)
	rm -rf $(APP)
	mkdir -p $(APP)/Contents/MacOS $(APP)/Contents/Resources
	cp $(BIN)/DispeekApp $(APP)/Contents/MacOS/
	cp Resources/Info.plist $(APP)/Contents/
	codesign --force --sign "$(SIGN_IDENTITY)" $(APP)

install: app
	-pkill -x DispeekApp
	rm -rf /Applications/Dispeek.app
	cp -R $(APP) /Applications/
	open /Applications/Dispeek.app

release: app
	cd build && rm -f Dispeek.zip && ditto -c -k --keepParent Dispeek.app Dispeek.zip
	cd build && LC_ALL=C shasum -a 256 Dispeek.zip > Dispeek.zip.sha256

# Renders the popover and panels with sample data, without touching the real display.
snapshots:
	swift build
	.build/debug/DispeekApp --snapshots build/snapshots

energy: app
	scripts/energy-check.sh $(APP)

test:
	swift test

clean:
	rm -rf .build build
