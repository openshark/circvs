# SwiftPM's global cache defaults to ~/Library/Caches, on the nearly full main drive.
CACHE := /Volumes/mini ext/dev/.swiftpm-cache
SWIFT_FLAGS := --cache-path "$(CACHE)"

.PHONY: build test run simqa

build:
	swift build $(SWIFT_FLAGS)

test:
	swift test $(SWIFT_FLAGS)

run:
	swift run $(SWIFT_FLAGS) App serve --hostname 127.0.0.1 --port 8080

simqa:
	SIM_QA=$${SIM_QA:-20} swift test $(SWIFT_FLAGS) --filter SimQA
	python3 -I qa/audit.py
