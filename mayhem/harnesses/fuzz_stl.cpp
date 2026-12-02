// STL import: admesh stl_open (ASCII/binary STL reader) on a file, as Biz::load_stl does, then the
// admesh repair API in the order PrusaSlicer's import repair uses it
// (slic3r-biz-algorithms TriangleMesh.cpp trianglemesh_repair_on_import, which itself needs qhull/
// clipper/TBB and is not built here) and the shared-vertex indexing that builds the TriangleMesh.
#include "admesh/stl.h"

#include <cstddef>
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <string>
#include <unistd.h>

extern "C" int LLVMFuzzerTestOneInput(const uint8_t* data, size_t size)
{
    const char* tmpdir = getenv("TMPDIR");
    std::string path = std::string(tmpdir && *tmpdir ? tmpdir : "/tmp") + "/fuzz_stl_XXXXXX.stl";
    int fd = mkstemps(path.data(), 4);
    if (fd < 0)
        return 0;
    size_t off = 0;
    while (off < size) {
        ssize_t n = write(fd, data + off, size - off);
        if (n <= 0)
            break;
        off += size_t(n);
    }
    close(fd);

    stl_file stl;
    if (stl_open(&stl, path.c_str())) {
        if (stl.stats.number_of_facets > 0) {
            stl_check_facets_exact(&stl);
            stl.stats.facets_w_1_bad_edge = stl.stats.connected_facets_2_edge - stl.stats.connected_facets_3_edge;
            stl.stats.facets_w_2_bad_edge = stl.stats.connected_facets_1_edge - stl.stats.connected_facets_2_edge;
            stl.stats.facets_w_3_bad_edge = stl.stats.number_of_facets - stl.stats.connected_facets_1_edge;
            float tolerance = (float)stl.stats.shortest_edge;
            float increment = (float)stl.stats.bounding_diameter / 10000.0f;
            for (int i = 0; i < 2 && stl.stats.connected_facets_3_edge < int(stl.stats.number_of_facets); ++i) {
                stl_check_facets_nearby(&stl, tolerance);
                tolerance += increment;
            }
            if (stl.stats.connected_facets_3_edge < int(stl.stats.number_of_facets))
                stl_remove_unconnected_facets(&stl);
            stl_fix_normal_directions(&stl);
            stl_fix_normal_values(&stl);
            stl_calculate_volume(&stl);
            stl_verify_neighbors(&stl);
        }
        indexed_triangle_set its;
        stl_generate_shared_vertices(&stl, its);
    }
    unlink(path.c_str());
    return 0;
}
