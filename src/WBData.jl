"""
    WBData

A Julia client for the World Bank Open Data API.

`WBData.data` pulls indicator series into a tidy `DataFrame`, paginating in the
background so large queries come back whole instead of stopping at the first page.
The metadata helpers (`indicators`, `countries`, `topics`, `sources`, `regions`,
`income_levels`, `lending_types`, `languages`) cache to disk, and
`search_indicators` and `search_countries` run over that cache without hitting the
network.

Nothing is exported. Call through the module, like `WBData.data("SP.POP.TOTL")`,
or pull in the names you use with `using WBData: data, indicators`.
"""
module WBData

using Dates
using DataFrames
using HTTP
using JSON3
using Preferences
using Scratch
using Serialization
using Tables

const CACHE_DIR = Ref{String}("")
const CACHE = Dict{String,Any}()
const CACHE_TTL = Ref{Period}(Day(7))

include("errors.jl")
include("types.jl")
include("config.jl")
include("api.jl")
include("http.jl")
include("pagination.jl")
include("cache.jl")
include("parse.jl")
include("metadata.jl")
include("utils.jl")
include("data.jl")
include("search.jl")

function __init__()
    CACHE_DIR[] = @get_scratch!("metadata")
    return nothing
end

end # module
