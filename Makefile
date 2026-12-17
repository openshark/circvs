# SwiftPM's global cache defaults to ~/Library/Caches, on the nearly full main drive.
CACHE := /Volumes/mini ext/dev/.swiftpm-cache
SWIFT_FLAGS := --cache-path "$(CACHE)"

.PHONY: build test run simrun simqa simcov probe qa-speedrun series seasons

build:
	swift build $(SWIFT_FLAGS)

test:
	FAST_ENGINE=1 swift test $(SWIFT_FLAGS)

run:
	swift run $(SWIFT_FLAGS) App serve --hostname 127.0.0.1 --port 8080

SIMRUN = "$(shell swift build -c release $(SWIFT_FLAGS) --show-bin-path)/SimRun"

simrun:
	swift build -c release $(SWIFT_FLAGS) --product SimRun

simqa: simrun
	$(SIMRUN) audit --races $${RACES:-20} --ruleset $${RULESET:-standard} $${OPTIONALS:+--optionals $$OPTIONALS} $${TRACK:+--track $$TRACK}
	python3 -I qa/audit.py

# Engine coverage of a set of races: make simcov SIM="--seed 7000 --races 100 --bots chaos:4,..." OUT=qa/runs COV=qa/coverage
# Every run adds to COV; `python3 -I qa/coverage.py` compares two of them.
COV_BUILD := .build/simcov
COV ?= qa/coverage
OUT ?= qa/runs
REPORT ?= qa/report.md
simcov:
	swift build -c release $(SWIFT_FLAGS) --scratch-path $(COV_BUILD) --product SimRun -Xswiftc -profile-generate -Xswiftc -profile-coverage-mapping
	mkdir -p "$(COV)"
	LLVM_PROFILE_FILE="$(COV)/%p.profraw" $(COV_BUILD)/release/SimRun audit $(SIM) --out "$(OUT)"
	python3 -I qa/audit.py "$(OUT)" "$(REPORT)"
	python3 -I qa/coverage.py $(COV_BUILD)/release/SimRun "$(COV)"

probe: simrun
	$(SIMRUN) probe --races $${PROBE:-200} --field $${FIELD:-basic}

qa-speedrun: simqa probe

# Stable series through the app's stable code (Tests/AppTests/StableSeriesSim.swift), then qa/series.py.
series:
	FAST_ENGINE=1 SERIES_OUT="$(CURDIR)/qa/series-runs" SERIES_COUNT=$${SERIES:-4} SERIES_RACES=$${RACES:-10} SERIES_RULESET=$${RULESET:-standard} \
		SERIES_OPTIONALS=$${OPTIONALS:-} SERIES_TRACK=$${TRACK:-oval} swift test $(SWIFT_FLAGS) --filter StableSeriesSim
	python3 -I qa/series.py qa/series-runs qa/series-report.md

# Whole seasons with betting, loans and skullduggery (Tests/AppTests/SeasonSim.swift), then qa/season.py. PEOPLE=1 BOTS=7 is one player against bot rivals.
seasons:
	FAST_ENGINE=1 SEASON_OUT="$(CURDIR)/qa/season-runs" SEASON_COUNT=$${SEASONS:-4} SEASON_RACES=$${RACES:-10} SEASON_SEED=$${SEED:-1} SEASON_BOTS=$${BOTS:-0} \
		SEASON_PEOPLE=$${PEOPLE:-5} \
		swift test $(SWIFT_FLAGS) --filter SeasonSim
	python3 -I qa/season.py qa/season-runs qa/season-report.md
