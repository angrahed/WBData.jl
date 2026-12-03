using Test
using Dates
using DataFrames
using JSON3
using WBData

const FIXTURES = joinpath(@__DIR__, "fixtures")
read_fixture(name) = read(joinpath(FIXTURES, name), String)

# Use a temp scratch directory so tests don't pollute user state.
mktempdir() do tmp
    WBData.CACHE_DIR[] = tmp
    empty!(WBData.CACHE)

    @testset "WBData" begin
        include("test_api.jl")
        include("test_http.jl")
        include("test_pagination.jl")
        include("test_parse.jl")
        include("test_cache.jl")
        include("test_metadata.jl")
        include("test_data.jl")
        include("test_search.jl")
        include("test_errors.jl")
        include("test_utils.jl")
        include("test_fixes.jl")
    end
end
