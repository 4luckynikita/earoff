APP = $(HOME)/Applications/EarOff.app
AGENT = $(HOME)/Library/LaunchAgents/local.EarOff.plist
DOMAIN = gui/$(shell id -u)

.PHONY: build install uninstall stop

build:
	mkdir -p build/EarOff.app/Contents/MacOS
	cp Info.plist build/EarOff.app/Contents/
	clang -fobjc-arc -Wall -O2 -framework Cocoa -framework IOBluetooth EarOff.m -o build/EarOff.app/Contents/MacOS/EarOff
	codesign --force --sign - build/EarOff.app

install: build
	@$(MAKE) stop
	mkdir -p "$(HOME)/Applications" "$(HOME)/Library/LaunchAgents"
	ditto build/EarOff.app "$(APP)"
	codesign --verify --strict "$(APP)"
	plutil -create xml1 "$(AGENT)"
	plutil -insert Label -string local.EarOff "$(AGENT)"
	plutil -insert ProgramArguments -array "$(AGENT)"
	plutil -insert ProgramArguments.0 -string "$(APP)/Contents/MacOS/EarOff" "$(AGENT)"
	plutil -insert KeepAlive -bool YES "$(AGENT)"
	launchctl bootstrap $(DOMAIN) "$(AGENT)"

stop:
	if launchctl print $(DOMAIN)/local.EarOff >/dev/null 2>&1; then launchctl bootout $(DOMAIN)/local.EarOff; fi

uninstall: stop
	if test -e "$(APP)"; then rm -r "$(APP)"; fi
	if test -e "$(AGENT)"; then rm "$(AGENT)"; fi
