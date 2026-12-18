.PHONY: app run install touches clean

app:
	./scripts/build-app.sh

run: app
	open build/BoringTrackpad.app

install: app
	rm -rf /Applications/BoringTrackpad.app
	cp -R build/BoringTrackpad.app /Applications/
	open /Applications/BoringTrackpad.app

touches: app
	build/BoringTrackpad.app/Contents/MacOS/BoringTrackpad --dump-touches

clean:
	rm -rf build .build
