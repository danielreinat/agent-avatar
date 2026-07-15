ERL_ROOT := $(shell erl -noshell -eval 'io:format("~s", [code:root_dir()]), halt().')
ERL_INCLUDE_DIR := $(ERL_ROOT)/usr/include
NATIVE_DIR := priv/native
NIF := $(NATIVE_DIR)/avatar_transparency.so

.PHONY: all clean

all: $(NIF)

$(NIF): c_src/avatar_transparency.m
	mkdir -p $(NATIVE_DIR)
	xcrun clang -fobjc-arc -fblocks -fPIC -dynamiclib -undefined dynamic_lookup \
		-I$(ERL_INCLUDE_DIR) -framework Cocoa -framework WebKit \
		-o $(NIF) c_src/avatar_transparency.m

clean:
	rm -f $(NIF)
