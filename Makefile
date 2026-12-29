.PHONY: build build-fast dmg sign-setup test
export TEST_FILTER

build-fast:
	bash scripts/native/build-fast.sh

build:
	bash scripts/native/build-island.sh

dmg:
	bash scripts/native/build-dmg.sh

sign-setup:
	bash scripts/native/setup-local-signing.sh

test:
	bash scripts/native/test-island.sh
