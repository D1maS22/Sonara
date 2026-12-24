#pragma once

#include <thread>
#include "common.hpp"

namespace sonara {

class AmbiEngine {
public:
    AmbiEngine() = default;
    ~AmbiEngine();

    void start();
    void stop();

private:
    void loop();
    std::thread worker_;
};

} // namespace sonara
