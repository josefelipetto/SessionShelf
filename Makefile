SHELL := /bin/bash
.PHONY: build test install run demo diagnose
build:
	./scripts/build.sh

test:
	swift run ShelfChecks
	swift run SessionShelf --render-demo .build/previews

install: build
	./scripts/install.sh

run: build
	open build/SessionShelf.app

demo:
	swift run SessionShelf --render-demo .build/previews

diagnose:
	swift run SessionShelf --diagnose

.PHONY: dmg
dmg:
	./scripts/package-dmg.sh

.PHONY: demo-video
demo-video:
	./scripts/render-demo-video.sh
