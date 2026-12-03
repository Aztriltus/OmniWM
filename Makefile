.PHONY: build localization-check localization-sync run dev-install use-dev use-release test-shards energy-profile test-skylight-live release-check

SWIFT := swift

build:
	swift build --arch arm64

localization-check: build
	python3 Scripts/localization.py check

localization-sync: build
	python3 Scripts/localization.py sync

run: dev-install

dev-install:
	./Scripts/omniwm-dev.sh install

use-dev:
	./Scripts/omniwm-dev.sh use dev

use-release:
	./Scripts/omniwm-dev.sh use release

test-shards:
	python3 Scripts/test_shards.py --swift "$(SWIFT)"$(if $(SHARDS), --shards $(SHARDS))

energy-profile:
	./Scripts/energy-profile.sh

test-skylight-live:
	OMNIWM_LIVE_CHECKS=1 "$(SWIFT)" test --filter SkyLightNativeSpaceInventoryLiveTests/testLiveTransactionMoveIsObservedThroughWindowServerBounds

release-check: localization-check
