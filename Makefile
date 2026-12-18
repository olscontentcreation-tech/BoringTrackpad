.PHONY: app run install touches clean

app:
	./scripts/build-app.sh

run: app
	open build/EdgeSlide.app

install: app
	rm -rf /Applications/EdgeSlide.app
	cp -R build/EdgeSlide.app /Applications/
	open /Applications/EdgeSlide.app

touches: app
	build/EdgeSlide.app/Contents/MacOS/EdgeSlide --dump-touches

clean:
	rm -rf build .build
