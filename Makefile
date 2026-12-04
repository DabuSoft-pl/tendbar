DERIVED := build
APP := $(DERIVED)/Build/Products/Debug/Tendbar.app
RELEASE_APP := $(DERIVED)/Build/Products/Release/Tendbar.app
INSTALL_DIR := /Applications

.PHONY: generate build test run install release beta publish screenshots clean

generate:
	xcodegen generate --quiet

build: generate
	xcodebuild -project Tendbar.xcodeproj -scheme Tendbar -configuration Debug -derivedDataPath $(DERIVED) -quiet build

test:
	cd Packages/TendbarKit && swift test

run: build
	open $(APP)

install: generate
	xcodebuild -project Tendbar.xcodeproj -scheme Tendbar -configuration Release -derivedDataPath $(DERIVED) -quiet build \
		CODE_SIGN_ENTITLEMENTS=Tendbar/Tendbar.local.entitlements
	pkill -x Tendbar || true
	rm -rf $(INSTALL_DIR)/Tendbar.app
	ditto $(RELEASE_APP) $(INSTALL_DIR)/Tendbar.app
	open $(INSTALL_DIR)/Tendbar.app

# Developer ID signed, notarized DMG with the Sparkle feed and deltas in build/release (scripts/release.sh lists every
# variable). The team and the notarytool profile default to Dabusoft's own; override them on the command line.
TEAM_ID ?= ZFG7SZ938C
NOTARY_PROFILE ?= dabusoft
release:
	TEAM_ID="$(TEAM_ID)" NOTARY_PROFILE="$(NOTARY_PROFILE)" scripts/release.sh

# Release and publish: `make beta NOTES="…"` or `make publish NOTES="…"` (scripts/publish.sh asks before building).
beta:
	scripts/publish.sh beta

publish:
	scripts/publish.sh release

screenshots: build
	$(APP)/Contents/MacOS/Tendbar -AppleLanguages "(en)" -screenshots docs/images

clean:
	rm -rf $(DERIVED) Tendbar.xcodeproj Packages/TendbarKit/.build
