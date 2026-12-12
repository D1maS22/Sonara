CXX ?= g++
CXXFLAGS ?= -O2 -std=c++20 -Wall -Wextra

all: sonara-ambi

sonara-ambi: sonara-ambi.cpp
	$(CXX) $(CXXFLAGS) -o $@ $<

install: sonara-ambi
	install -Dm755 sonara-ambi $(DESTDIR)$(HOME)/.local/bin/sonara-ambi

clean:
	rm -f sonara-ambi

.PHONY: all install clean
