.PHONY: resolve build test check project app notarize boot-assets dnsmasq licenses source-offer clean

resolve:
	swift package resolve

build:
	swift build

test:
	swift test

check:
	./Scripts/check.sh

app:
	./Scripts/build-app.sh

notarize:
	./Scripts/notarize.sh

boot-assets:
	./Scripts/fetch-boot-assets.sh

dnsmasq:
	./Scripts/build-dnsmasq.sh

licenses:
	./Scripts/fetch-license-texts.sh

source-offer:
	./Scripts/fetch-source-offer.sh

project:
	xcodegen generate

clean:
	swift package clean
	@if [ -d PXEStudio.xcodeproj ]; then \
		xcodebuild -project PXEStudio.xcodeproj -scheme "PXE Studio" clean CODE_SIGNING_ALLOWED=NO; \
	fi
	@echo "Release archives under dist/ are intentionally preserved."
