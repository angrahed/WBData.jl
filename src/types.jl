struct Indicator
    id::String
    name::String
    unit::String
    source_id::String
    source_value::String
    source_note::String
    source_organization::String
    topics::Vector{NamedTuple{(:id, :value), Tuple{String, String}}}
end

struct Country
    iso3c::String
    iso2c::String
    name::String
    capital_city::String
    longitude::Union{Float64, Missing}
    latitude::Union{Float64, Missing}
    region_id::String
    region_iso2c::String
    region_value::String
    admin_region_id::String
    admin_region_iso2c::String
    admin_region_value::String
    income_level_id::String
    income_level_iso2c::String
    income_level_value::String
    lending_type_id::String
    lending_type_iso2c::String
    lending_type_value::String
end

struct PageMeta
    page::Int
    pages::Int
    per_page::Int
    total::Int
    sourceid::Union{String, Nothing}
    lastupdated::Union{String, Nothing}
end
