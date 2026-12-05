KEY   ?= F4
PLAY  ?=
BIN   = $(HOME)/.local/bin/spotify-liked
PLIST = $(HOME)/Library/LaunchAgents/spotify-liked.plist

install:
	mkdir -p $(dir $(BIN)) $(dir $(PLIST))
	swiftc -O main.swift -o $(BIN)
	sed "s|BIN|$(BIN)|; s|KEY|$(KEY)|; s|PLAY|$(if $(PLAY),--play,)|" spotify-liked.plist > $(PLIST)
	-launchctl bootout gui/$$(id -u) $(PLIST) 2>/dev/null
	launchctl bootstrap gui/$$(id -u) $(PLIST)

uninstall:
	-launchctl bootout gui/$$(id -u) $(PLIST)
	hidutil property --set '{"UserKeyMapping":[]}' >/dev/null
	rm -f $(BIN) $(PLIST)
