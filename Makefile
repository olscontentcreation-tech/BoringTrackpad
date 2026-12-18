.PHONY: app run install release touches knocks test clean

app:
	./scripts/build-app.sh

run: app
	open build/BoringTrackpad.app

install: app
	rm -rf /Applications/BoringTrackpad.app
	cp -R build/BoringTrackpad.app /Applications/
	open /Applications/BoringTrackpad.app

# Universal zip for a GitHub release.
release:
	UNIVERSAL=1 ./scripts/build-app.sh
	ditto -c -k --norsrc --noextattr --keepParent build/BoringTrackpad.app build/BoringTrackpad.zip
	cd build && shasum -a 256 BoringTrackpad.zip > BoringTrackpad.zip.sha256

touches: app
	build/BoringTrackpad.app/Contents/MacOS/BoringTrackpad --dump-touches

knocks: app
	build/BoringTrackpad.app/Contents/MacOS/BoringTrackpad --dump-knocks

# Detector tests on synthetic data; no trackpad or motion sensor needed.
test:
	mkdir -p build
	swiftc -module-name DetectorTests -o build/detector-tests \
		Sources/BoringTrackpad/Knocks.swift Sources/BoringTrackpad/MiddleClick.swift \
		Sources/BoringTrackpad/Trackpad.swift Tests/main.swift
	build/detector-tests

clean:
	rm -rf build .build
