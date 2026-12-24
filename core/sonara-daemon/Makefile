CXX ?= g++
CXXFLAGS ?= -std=c++20 -O3
LDFLAGS ?= -lsqlite3 -lcurl -lssl -lcrypto -lpthread

all: nitrad

nitrad: main.cpp config.hpp
	$(CXX) $(CXXFLAGS) main.cpp -o nitrad $(LDFLAGS)

clean:
	rm -f nitrad

.PHONY: all clean
