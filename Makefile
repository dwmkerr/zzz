APP := build/Zzz.app
BIN := $(APP)/Contents/MacOS/Zzz
HELPER := $(APP)/Contents/MacOS/ZzzHelper
SOURCES := app/main.swift app/shared.swift
HELPER_SOURCES := app/helper/main.swift app/shared.swift
TARGET := macos13.0
# Set CODESIGN_IDENTITY to a Developer ID or Apple Development identity to sign with it;
# the lid helper only works in a signed build. Empty means ad-hoc.
SIGN := codesign --force --sign "$${CODESIGN_IDENTITY:--}" $${CODESIGN_IDENTITY:+--options runtime --timestamp}

default: help

.PHONY: help
help: # Show help for each of the Makefile recipes.
	@grep -E '^[a-zA-Z0-9 -]+:.*#'  Makefile | sort | while read -r l; do printf "\033[1;32m$$(echo $$l | cut -f 1 -d':')\033[00m:$$(echo $$l | cut -f 2- -d'#')\n"; done

.PHONY: build
build: # Build a universal (Apple Silicon + Intel) Zzz.app into build/.
	mkdir -p $(APP)/Contents/MacOS $(APP)/Contents/Library/LaunchDaemons build/arch
	swiftc -O -target arm64-apple-$(TARGET) -o build/arch/Zzz-arm64 $(SOURCES)
	swiftc -O -target x86_64-apple-$(TARGET) -o build/arch/Zzz-x86_64 $(SOURCES)
	swiftc -O -target arm64-apple-$(TARGET) -o build/arch/ZzzHelper-arm64 $(HELPER_SOURCES)
	swiftc -O -target x86_64-apple-$(TARGET) -o build/arch/ZzzHelper-x86_64 $(HELPER_SOURCES)
	lipo -create -output $(BIN) build/arch/Zzz-arm64 build/arch/Zzz-x86_64
	lipo -create -output $(HELPER) build/arch/ZzzHelper-arm64 build/arch/ZzzHelper-x86_64
	cp app/Info.plist $(APP)/Contents/Info.plist
	cp app/com.dwmkerr.zzz.helper.plist $(APP)/Contents/Library/LaunchDaemons/
	@# Sign inside out: the helper first, with the identifier Zzz checks it against.
	$(SIGN) --identifier com.dwmkerr.zzz.helper $(HELPER)
	$(SIGN) $(APP)

.PHONY: run
run: build # Build and launch from build/.
	-pkill -x Zzz
	open $(APP)

.PHONY: install
install: build # Build, copy to /Applications and launch.
	-pkill -x Zzz
	rm -rf /Applications/Zzz.app
	cp -R $(APP) /Applications/Zzz.app
	open /Applications/Zzz.app

.PHONY: uninstall
uninstall: # Quit Zzz, remove its lid helper and login item, and delete it (keeps the sudoers rule; see unsudoers).
	-pkill -x Zzz
	-/Applications/Zzz.app/Contents/MacOS/Zzz --unregister
	rm -rf /Applications/Zzz.app

.PHONY: sudoers
sudoers: # Let Zzz change lid-closed sleep without a password prompt (asks for sudo once).
	@# Check the rule before it goes live: a broken file in sudoers.d breaks sudo.
	mkdir -p build
	echo "$(USER) ALL=(root) NOPASSWD: /usr/bin/pmset -a disablesleep 0, /usr/bin/pmset -a disablesleep 1" \
		> build/zzz-pmset
	visudo -cf build/zzz-pmset
	sudo install -m 440 -o root -g wheel build/zzz-pmset /etc/sudoers.d/zzz-pmset

.PHONY: unsudoers
unsudoers: # Remove the sudoers rule added by make sudoers.
	sudo rm -f /etc/sudoers.d/zzz-pmset

.PHONY: zip
zip: build # Package build/Zzz.zip for a release.
	cd build && rm -f Zzz.zip && ditto -c -k --keepParent Zzz.app Zzz.zip

.PHONY: demo-svg
demo-svg: # Render the README animation to docs/demo.svg.
	python3 docs/demo/render.py

.PHONY: log
log: # Show the Zzz event log.
	cat ~/Library/Logs/Zzz/zzz.log

.PHONY: clean
clean: # Remove build output.
	rm -rf build
