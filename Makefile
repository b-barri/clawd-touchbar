APP_NAME    := Clawd
BUNDLE_DIR  := $(APP_NAME).app
EXECUTABLE  := .build/release/$(APP_NAME)
SPRITES_SRC := Resources/sprites

.PHONY: all build bundle sign run clean

all: sign

build:
	swift build -c release

bundle: build
	rm -rf $(BUNDLE_DIR)
	mkdir -p $(BUNDLE_DIR)/Contents/MacOS
	mkdir -p $(BUNDLE_DIR)/Contents/Resources
	cp Info.plist $(BUNDLE_DIR)/Contents/Info.plist
	cp $(EXECUTABLE) $(BUNDLE_DIR)/Contents/MacOS/$(APP_NAME)
	@if [ -d $(SPRITES_SRC) ] && [ "$$(ls -A $(SPRITES_SRC) 2>/dev/null)" ]; then \
		cp -R $(SPRITES_SRC)/. $(BUNDLE_DIR)/Contents/Resources/; \
	fi

sign: bundle
	codesign --sign - --force --deep $(BUNDLE_DIR)
	@echo "Built $(BUNDLE_DIR) — run: open $(BUNDLE_DIR)"

run: sign
	./$(BUNDLE_DIR)/Contents/MacOS/$(APP_NAME)

clean:
	rm -rf .build $(BUNDLE_DIR)
