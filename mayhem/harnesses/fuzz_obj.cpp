// OBJ import: slic3r-shared Biz/Format/objparser.cpp ObjParser::objparse(const char* path, ...), the
// reader Biz::load_obj (Biz/Format/OBJ.cpp) calls on a user's .obj file. The input is handed over as
// a file, the same way the app does, through an in-memory memfd so no disk write happens per input.
// The rest of load_obj (building a TriangleMesh) needs the slic3r-shared/biz-algorithms stack and is
// not built here.
#include "Slic3r/Biz/Format/objparser.hpp"

#include <cstddef>
#include <cstdint>
#include <cstdio>
#include <string>
#include <sys/mman.h>
#include <unistd.h>

extern "C" int LLVMFuzzerTestOneInput(const uint8_t* data, size_t size)
{
    int fd = memfd_create("fuzz_obj", 0);
    if (fd < 0)
        return 0;
    size_t off = 0;
    while (off < size) {
        ssize_t n = write(fd, data + off, size - off);
        if (n <= 0)
            break;
        off += size_t(n);
    }
    std::string path = "/proc/self/fd/" + std::to_string(fd);
    ObjParser::ObjData obj;   // fresh state per input
    (void)ObjParser::objparse(path.c_str(), obj);
    close(fd);
    return 0;
}
