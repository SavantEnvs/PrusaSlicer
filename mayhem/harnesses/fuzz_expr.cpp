// Preset expression language (slic3r-shared Biz/Expr): compatibility conditions and computed values
// in preset/vendor bundle files are parsed with Expr::Parser (boost::spirit grammar), simplified and
// evaluated. Variables mirror upstream's src/slic3r-shared/test/Slic3r/Biz/Expr/EvalTests.cpp.
#include "Slic3r/Biz/Expr/Eval.hpp"
#include "Slic3r/Biz/Expr/Parser.hpp"
#include "Slic3r/Biz/Expr/Simplify.hpp"

#include <cstddef>
#include <cstdint>
#include <exception>
#include <string_view>

using namespace Slic3r::Biz::Expr;

extern "C" int LLVMFuzzerTestOneInput(const uint8_t* data, size_t size)
{
    std::string_view source(reinterpret_cast<const char*>(data), size);
    try {
        Parser parser;
        auto ast = parser.parse(source);
        auto simplified = simplify(ast);
        Eval e;   // fresh evaluator per input
        e.set_var("number", "321321890");
        e.set_var("name", "abc");
        e.set_var("printer_model", "MK4S");
        e.set_var("nozzle_diameter", Value{0.4});
        e.set_var("single_extruder_multi_material", Value{false});
        (void)e.eval(ast);
        (void)e.eval(simplified);
    } catch (const std::exception&) {
        // ParseError / EvalError are the documented failure modes.
    }
    return 0;
}
