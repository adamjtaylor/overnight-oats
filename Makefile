.PHONY: project open build run release install test clean fmt deps

PROJECT := OvernightOats.xcodeproj
SCHEME := OvernightOats

project:
	@which xcodegen > /dev/null || (echo "xcodegen not installed. Run: brew install xcodegen" && exit 1)
	xcodegen generate

open: project
	open $(PROJECT)

build: project
	xcodebuild -project $(PROJECT) -scheme $(SCHEME) -configuration Debug -destination 'platform=macOS' build

run: build
	@echo "Launching OvernightOats..."
	@xcodebuild -project $(PROJECT) -scheme $(SCHEME) -configuration Debug -showBuildSettings 2>/dev/null | grep -m1 BUILT_PRODUCTS_DIR | awk '{print $$3}' | xargs -I {} open "{}/OvernightOats.app"

release: project
	@# Force asset catalog recompile so icon changes always land in the bundle.
	@find App/Assets.xcassets -type f \( -name '*.png' -o -name '*.json' \) -exec touch {} +
	xcodebuild -project $(PROJECT) -scheme $(SCHEME) -configuration Release -destination 'platform=macOS' clean build

install: release
	@RELEASE_APP=$$(xcodebuild -project $(PROJECT) -scheme $(SCHEME) -configuration Release -showBuildSettings 2>/dev/null | awk '/BUILT_PRODUCTS_DIR/{print $$3}' | head -1)/OvernightOats.app && \
	  echo "Installing $$RELEASE_APP → /Applications/OvernightOats.app" && \
	  pkill -f OvernightOats || true; sleep 1; \
	  rm -rf /Applications/OvernightOats.app && \
	  ditto "$$RELEASE_APP" /Applications/OvernightOats.app && \
	  /System/Library/Frameworks/CoreServices.framework/Versions/A/Frameworks/LaunchServices.framework/Versions/A/Support/lsregister -f -R /Applications/OvernightOats.app && \
	  killall Dock 2>/dev/null || true; \
	  killall Finder 2>/dev/null || true; \
	  echo "Done. Launch: open /Applications/OvernightOats.app"

# Nuclear option: clear macOS' icon cache when the Dock keeps showing stale art.
icon-cache-flush:
	@find /private/var/folders -name 'com.apple.dock.iconcache' -delete 2>/dev/null || true
	rm -rfv ~/Library/Caches/com.apple.iconservices.store 2>/dev/null || true
	killall Dock; killall Finder
	@echo "Icon cache flushed. May take a few seconds to repopulate."

test:
	swift test

clean:
	rm -rf .build $(PROJECT) build DerivedData

fmt:
	@which swift-format > /dev/null && swift-format -i -r Sources Tests App || echo "Install swift-format: brew install swift-format"

deps:
	@echo "Required tools:"
	@printf "  xcodegen: "; which xcodegen || echo "MISSING (brew install xcodegen)"
	@printf "  swift:    "; which swift || echo "MISSING"
	@printf "  ollama:   "; which ollama || echo "MISSING (brew install ollama)"
	@printf "  Xcode:    "; (xcode-select -p | grep -q Xcode.app) && echo "OK" || echo "MISSING — install Xcode.app from the App Store, then: sudo xcode-select -s /Applications/Xcode.app/Contents/Developer"
