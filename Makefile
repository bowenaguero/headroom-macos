.PHONY: build test app run install clean

build:
	swift build

test:
	swift test

app:
	scripts/bundle.sh

run: app
	open dist/Headroom.app

install: app
	rm -rf /Applications/Headroom.app
	cp -R dist/Headroom.app /Applications/
	open /Applications/Headroom.app

clean:
	rm -rf .build dist
