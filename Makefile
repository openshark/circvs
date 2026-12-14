# SwiftPM's global cache defaults to ~/Library/Caches, on the nearly full main drive.
CACHE := /Volumes/mini ext/dev/.swiftpm-cache
SWIFT_FLAGS := --cache-path "$(CACHE)"

.PHONY: build test run simrun simqa probe qa-speedrun

build:
	swift build $(SWIFT_FLAGS)

test:
	swift test $(SWIFT_FLAGS)

run:
	swift run $(SWIFT_FLAGS) App serve --hostname 127.0.0.1 --port 8080

SIMRUN = "$(shell swift build -c release $(SWIFT_FLAGS) --show-bin-path)/SimRun"

simrun:
	swift build -c release $(SWIFT_FLAGS) --product SimRun

simqa: simrun
	$(SIMRUN) audit --races $${RACES:-20} --ruleset $${RULESET:-standard} $${OPTIONALS:+--optionals $$OPTIONALS} $${TRACK:+--track $$TRACK}
	python3 -I qa/audit.py

probe: simrun
	$(SIMRUN) probe --races $${PROBE:-200} --field $${FIELD:-basic}

qa-speedrun: simqa probe
