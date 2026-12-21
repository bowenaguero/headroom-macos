.PHONY: doctor build test app run install clean

doctor:
	scripts/check-toolchain.sh

build: doctor
	swift build

test: doctor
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
