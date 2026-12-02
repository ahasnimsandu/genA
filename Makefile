APP_NAME := genA

.PHONY: build release app run clean format

build:
	swift build --build-system native

release:
	swift build --build-system native -c release

app:
	Scripts/build-app.sh release

run: app
	open build/genA.app

clean:
	rm -rf .build build

format:
	swift-format --in-place --recursive Sources 2>/dev/null || true
