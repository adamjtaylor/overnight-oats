.PHONY: project open build run test clean fmt deps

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
