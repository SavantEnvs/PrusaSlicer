// Custom G-code macro language (slic3r-biz-parser PlaceholderParser): start/end/toolchange G-code
// templates come from user/vendor presets and from 3MF projects and G-code-embedded configs, and are
// evaluated with PlaceholderParser::process() (boost::spirit grammar: expressions, if/elsif/else,
// local/global variables, vectors, string functions, regex matching). The fixed config mirrors
// upstream's src/slic3r-biz-parser/test/Slic3r/Biz/Parser/ParserTests.cpp.
#include "Slic3r/Biz/Parser/PlaceholderParser.hpp"

#include <cstddef>
#include <cstdint>
#include <exception>
#include <optional>
#include <string>
#include <vector>

using Slic3r::Biz::Parser::PlaceholderParser;
using Slic3r::Biz::Parser::IO::Config;

extern "C" int LLVMFuzzerTestOneInput(const uint8_t* data, size_t size)
{
    // Fresh parser, config and context per input: nothing carries over between inputs.
    Config config;
    config.set("printer_notes", std::string{"  PRINTER_VENDOR_PRUSA3D  PRINTER_MODEL_MK2  "});
    config.set("nozzle_diameter", std::vector<double>{0.6, 0.6, 0.6, 0.6});
    config.set("temperature", std::vector<int>{357, 359, 363, 378});
    config.set("idle_temperature", std::vector<std::optional<int>>{100, std::nullopt, 200});
    config.set("filament_type", std::vector<std::string>{"PLA", "PETG"});
    config.set("layer_height", 0.2);
    config.set("first_layer_temperature", std::vector<int>{215, 240});

    PlaceholderParser parser;
    parser.apply_config(config);
    parser.set("foo", 0);
    parser.set("bar", 2);
    parser.set("num_extruders", 4);

    std::string templ(reinterpret_cast<const char*>(data), size);
    PlaceholderParser::ContextData context;
    Config outputs;
    try {
        (void)parser.process(templ, 1, nullptr, &outputs, &context);
    } catch (const std::exception&) {
        // Syntax and evaluation errors are reported as exceptions by design.
    }
    return 0;
}
