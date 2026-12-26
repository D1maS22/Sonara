CXX ?= g++
CXXFLAGS ?= -std=c++20 -O3
LDFLAGS ?= -lsqlite3 -lcurl -lssl -lcrypto -lpthread
TARGET ?= sonarad

all: $(TARGET)

$(TARGET): main.cpp config.hpp
	$(CXX) $(CXXFLAGS) main.cpp -o $(TARGET) $(LDFLAGS)

clean:
	rm -f $(TARGET)

.PHONY: all clean
