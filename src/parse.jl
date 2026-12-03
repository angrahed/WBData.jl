# JSON3 surfaces JSON null as `nothing` in normal use, but typed reads can yield
# `JSON3.Null`. Catch the no-value-shaped-types here so downstream code never
# sees the literal string "null" leaking into id columns.
const _NULLISH_STRINGS = Set(["null", "Null", "NULL"])

_to_string(::Nothing) = ""
_to_string(::Missing) = ""
# The API pads some labels (e.g. the region "Sub-Saharan Africa "), so trim.
function _to_string(x::AbstractString)
    s = strip(x)
    return s in _NULLISH_STRINGS ? "" : String(s)
end
_to_string(x) = string(x)

_is_nullish(::Nothing) = true
_is_nullish(::Missing) = true
_is_nullish(x) = false
function _is_nullish(x::AbstractString)
    s = strip(x)
    return isempty(s) || s in _NULLISH_STRINGS
end

function _safe_get(o, k)
    v = try
        get(o, k, nothing)
    catch
        return nothing
    end
    # JSON3.Null prints as "null" but isa StructTypes.Null in newer JSON3; be defensive.
    if v !== nothing && hasmethod(isnothing, Tuple{typeof(v)})
        # nothing
    end
    nameof_t = nameof(typeof(v))
    if nameof_t === :Null
        return nothing
    end
    return v
end

_get_str(o, k) = _to_string(_safe_get(o, k))
_get_str(o, k, default) = let v = _safe_get(o, k)
    v === nothing ? _to_string(default) : _to_string(v)
end

function _get_nested_str(o, parent::Symbol, child::Symbol; default = "")
    p = _safe_get(o, parent)
    p === nothing && return default
    v = _safe_get(p, child)
    return v === nothing ? default : _to_string(v)
end

function _get_float(o, k)
    v = _safe_get(o, k)
    v === nothing && return missing
    v isa Number && return Float64(v)
    if v isa AbstractString
        s = strip(v)
        (isempty(s) || s in _NULLISH_STRINGS) && return missing
        return tryparse(Float64, s) |> (x -> x === nothing ? missing : x)
    end
    return missing
end

function _get_int(o, k)
    v = _safe_get(o, k)
    v === nothing && return missing
    v isa Integer && return Int(v)
    v isa Number && return Int(v)
    if v isa AbstractString
        s = strip(v)
        (isempty(s) || s in _NULLISH_STRINGS) && return missing
        return tryparse(Int, s) |> (x -> x === nothing ? missing : x)
    end
    return missing
end

# ---------- Metadata parsers ----------

function parse_indicators(rows)
    n = length(rows)
    id        = Vector{String}(undef, n)
    name      = Vector{String}(undef, n)
    unit      = Vector{String}(undef, n)
    src_id    = Vector{String}(undef, n)
    src_value = Vector{String}(undef, n)
    src_note  = Vector{String}(undef, n)
    src_org   = Vector{String}(undef, n)
    topic_ids = Vector{String}(undef, n)
    topic_vals = Vector{String}(undef, n)

    buf = IOBuffer()
    function join_into!(field::Symbol, topics)
        first = true
        for t in topics
            v = _safe_get(t, field)
            v === nothing && continue
            if !first
                print(buf, ';')
            end
            print(buf, _to_string(v))
            first = false
        end
        out = String(take!(buf))
        return out
    end

    for (i, r) in enumerate(rows)
        id[i]        = _get_str(r, :id)
        name[i]      = _get_str(r, :name)
        unit[i]      = _get_str(r, :unit)
        src_id[i]    = _get_nested_str(r, :source, :id)
        src_value[i] = _get_nested_str(r, :source, :value)
        src_note[i]  = _get_str(r, :sourceNote)
        src_org[i]   = _get_str(r, :sourceOrganization)
        topics = _safe_get(r, :topics)
        if topics === nothing || isempty(topics)
            topic_ids[i]  = ""
            topic_vals[i] = ""
        else
            topic_ids[i]  = join_into!(:id, topics)
            topic_vals[i] = join_into!(:value, topics)
        end
    end
    return DataFrame(
        indicator_id = id,
        indicator    = name,
        unit         = unit,
        source_id    = src_id,
        source       = src_value,
        source_note  = src_note,
        source_organization = src_org,
        topic_ids    = topic_ids,
        topics       = topic_vals,
    )
end

function parse_countries(rows)
    n = length(rows)
    iso3c = Vector{String}(undef, n)
    iso2c = Vector{String}(undef, n)
    name  = Vector{String}(undef, n)
    capital = Vector{String}(undef, n)
    longitude = Vector{Union{Float64, Missing}}(undef, n)
    latitude  = Vector{Union{Float64, Missing}}(undef, n)
    region_id = Vector{String}(undef, n)
    region_iso2c = Vector{String}(undef, n)
    region = Vector{String}(undef, n)
    admin_region_id = Vector{String}(undef, n)
    admin_region_iso2c = Vector{String}(undef, n)
    admin_region = Vector{String}(undef, n)
    income_level_id = Vector{String}(undef, n)
    income_level_iso2c = Vector{String}(undef, n)
    income_level = Vector{String}(undef, n)
    lending_type_id = Vector{String}(undef, n)
    lending_type_iso2c = Vector{String}(undef, n)
    lending_type = Vector{String}(undef, n)

    for (i, r) in enumerate(rows)
        iso3c[i]   = _get_str(r, :id)
        iso2c[i]   = _get_str(r, :iso2Code)
        name[i]    = _get_str(r, :name)
        capital[i] = _get_str(r, :capitalCity)
        longitude[i] = _get_float(r, :longitude)
        latitude[i]  = _get_float(r, :latitude)
        region_id[i]    = _get_nested_str(r, :region, :id)
        region_iso2c[i] = _get_nested_str(r, :region, :iso2code)
        region[i]       = _get_nested_str(r, :region, :value)
        admin_region_id[i]    = _get_nested_str(r, :adminregion, :id)
        admin_region_iso2c[i] = _get_nested_str(r, :adminregion, :iso2code)
        admin_region[i]       = _get_nested_str(r, :adminregion, :value)
        income_level_id[i]    = _get_nested_str(r, :incomeLevel, :id)
        income_level_iso2c[i] = _get_nested_str(r, :incomeLevel, :iso2code)
        income_level[i]       = _get_nested_str(r, :incomeLevel, :value)
        lending_type_id[i]    = _get_nested_str(r, :lendingType, :id)
        lending_type_iso2c[i] = _get_nested_str(r, :lendingType, :iso2code)
        lending_type[i]       = _get_nested_str(r, :lendingType, :value)
    end
    return DataFrame(
        iso3c = iso3c, iso2c = iso2c, country = name, capital_city = capital,
        longitude = longitude, latitude = latitude,
        region_id = region_id, region_iso2c = region_iso2c, region = region,
        admin_region_id = admin_region_id, admin_region_iso2c = admin_region_iso2c,
        admin_region = admin_region,
        income_level_id = income_level_id, income_level_iso2c = income_level_iso2c,
        income_level = income_level,
        lending_type_id = lending_type_id, lending_type_iso2c = lending_type_iso2c,
        lending_type = lending_type,
    )
end

function parse_topics(rows)
    DataFrame(
        topic_id = [_get_str(r, :id) for r in rows],
        topic    = [_get_str(r, :value) for r in rows],
        note     = [_get_str(r, :sourceNote) for r in rows],
    )
end

function parse_sources(rows)
    DataFrame(
        source_id     = [_get_str(r, :id) for r in rows],
        last_updated  = [_get_str(r, :lastupdated) for r in rows],
        name          = [_get_str(r, :name) for r in rows],
        code          = [_get_str(r, :code) for r in rows],
        description   = [_get_str(r, :description) for r in rows],
        url           = [_get_str(r, :url) for r in rows],
        data_availability = [_get_str(r, :dataavailability) for r in rows],
        metadata_availability = [_get_str(r, :metadataavailability) for r in rows],
        concepts      = [_get_str(r, :concepts) for r in rows],
    )
end

function parse_regions(rows)
    DataFrame(
        region_id    = [_get_str(r, :id) for r in rows],
        region_code  = [_get_str(r, :code) for r in rows],
        region_iso2c = [_get_str(r, :iso2code) for r in rows],
        region       = [_get_str(r, :name) for r in rows],
    )
end

function parse_income_levels(rows)
    DataFrame(
        income_level_id    = [_get_str(r, :id) for r in rows],
        income_level_iso2c = [_get_str(r, :iso2code) for r in rows],
        income_level       = [_get_str(r, :value) for r in rows],
    )
end

function parse_lending_types(rows)
    DataFrame(
        lending_type_id    = [_get_str(r, :id) for r in rows],
        lending_type_iso2c = [_get_str(r, :iso2code) for r in rows],
        lending_type       = [_get_str(r, :value) for r in rows],
    )
end

function parse_languages(rows)
    DataFrame(
        code = [_get_str(r, :code) for r in rows],
        name = [_get_str(r, :name) for r in rows],
        native_form = [_get_str(r, :nativeForm, "") for r in rows],
    )
end

# ---------- Observation parser ----------

"""
    parse_date(s::AbstractString) -> (value, frequency)

Parse a World Bank date string. Accepts `"YYYY"`, `"YYYYQn"`, `"YYYYMmm"`,
or empty/`"null"` (returns `(missing, :unknown)`). Annual returns an `Int`,
quarterly/monthly an anchored `Date`.
"""
function parse_date(s::AbstractString)
    s = strip(s)
    if isempty(s) || s in _NULLISH_STRINGS
        return missing, :unknown
    end
    if occursin('Q', s)
        parts = split(s, 'Q')
        y = tryparse(Int, parts[1])
        q = tryparse(Int, parts[2])
        (y === nothing || q === nothing) && return missing, :unknown
        (1 <= q <= 4) || return missing, :unknown
        return Date(y, 3 * (q - 1) + 1, 1), :quarterly
    elseif occursin('M', s)
        parts = split(s, 'M')
        y = tryparse(Int, parts[1])
        m = tryparse(Int, parts[2])
        (y === nothing || m === nothing) && return missing, :unknown
        (1 <= m <= 12) || return missing, :unknown
        return Date(y, m, 1), :monthly
    else
        y = tryparse(Int, s)
        y === nothing && return missing, :unknown
        return y, :annual
    end
end

# Observations also surface a `lastupdated` field from the page meta. The
# parser accepts an optional `last_updated` string to attach to every row.
function parse_observations(rows; last_updated::AbstractString = "")
    n = length(rows)
    indicator_id = Vector{String}(undef, n)
    indicator    = Vector{String}(undef, n)
    iso3c = Vector{String}(undef, n)
    country_id = Vector{String}(undef, n)
    country_name = Vector{String}(undef, n)
    date_str = Vector{String}(undef, n)
    value = Vector{Union{Float64, Missing}}(undef, n)
    unit  = Vector{String}(undef, n)
    obs_status = Vector{String}(undef, n)
    decimal = Vector{Union{Int, Missing}}(undef, n)

    for (i, r) in enumerate(rows)
        indicator_id[i] = _get_nested_str(r, :indicator, :id)
        indicator[i]    = _get_nested_str(r, :indicator, :value)
        iso3c[i]        = _get_str(r, :countryiso3code)
        country_id[i]   = _get_nested_str(r, :country, :id)
        country_name[i] = _get_nested_str(r, :country, :value)
        date_str[i]     = _get_str(r, :date)
        value[i]        = _get_float(r, :value)
        unit[i]         = _get_str(r, :unit)
        obs_status[i]   = _get_str(r, :obs_status)
        decimal[i]      = _get_int(r, :decimal)
    end

    return DataFrame(
        indicator_id = indicator_id,
        indicator    = indicator,
        iso3c        = iso3c,
        country_id   = country_id,
        country      = country_name,
        date         = date_str,
        value        = value,
        unit         = unit,
        obs_status   = obs_status,
        decimal      = decimal,
        last_updated = fill(String(last_updated), n),
    )
end
