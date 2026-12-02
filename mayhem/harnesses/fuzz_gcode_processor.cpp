// G-code processor (G-code viewer / time estimator): libpgcode Processor over an arbitrary buffer,
// as GCode.cpp / the viewer do: detect the producing slicer, then run the full line parser +
// G/M-code handlers + comment-tag parsing + time estimator and finalize the result.
// The extract_processor_config_from_*_gcode() helpers are not called: at this revision they end in
// an unconditional PANIC("Must load hw config!") and nothing in the app calls them.
#include "Slic3r/Biz/libpgcode/Processor.hpp"
#include "Slic3r/Biz/libpgcode/ProcessorConfig.hpp"

#include <cstddef>
#include <cstdint>
#include <exception>
#include <string>

using namespace Slic3r::Biz::libpgcode;

extern "C" int LLVMFuzzerTestOneInput(const uint8_t* data, size_t size)
{
    std::string gcode(reinterpret_cast<const char*>(data), size);
    try {
        GCodeProducer producer = detect_producer(gcode);
        ProcessorConfig config;
        config.producer = producer;
        Processor processor(std::move(config));
        processor.process_buffer(std::move(gcode));
        ProcessorResult result = processor.finalize();
        (void)result.color_strings_for_color_print();
    } catch (const std::exception&) {
        // Malformed config values are reported as exceptions by design.
    }
    return 0;
}
