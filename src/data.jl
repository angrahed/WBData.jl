"""
    data(indicator; country=:countries_only, date=nothing, mrv=nothing,
         gapfill=false, freq=:annual, language=default_language(), wide=false,
         include_unknown_regions=false, cache=true,
         enrich=true, per_page=10_000, date_as=:auto) -> DataFrame

Fetch one or more World Bank indicators. `indicator` accepts a single id or a
`Vector{<:AbstractString}`; vectors are fetched concurrently. Returns a long
`DataFrame` with columns `(iso3c, iso2c, country, indicator_id, indicator,
date, value, unit, obs_status, last_updated)`. Pass `wide=true` to pivot to one
column per indicator (id columns: `iso3c`, `iso2c`, `country`, `date`).

Defaults to `country=:countries_only` (real countries, no aggregates) per the
"principle of least surprise" for econometric work; pass `country=:all` to
include WLD/HIC/etc.

Rows keep the order in which the API returns them. A row the country table
cannot identify (no ISO-3 code and no usable country id) is dropped unless
`include_unknown_regions=true`. A query with no observations returns the same
columns, with the same element types, and no rows.
"""
function data(indicator;
              country = :countries_only,
              date = nothing,
              mrv::Union{Nothing, Integer} = nothing,
              gapfill::Bool = false,
              freq::Symbol = :annual,
              language::AbstractString = default_language(),
              wide::Bool = false,
              include_unknown_regions::Bool = false,
              cache::Bool = true,
              enrich::Bool = true,
              per_page::Integer = 10_000,
              date_as::Symbol = :auto)
    inds = _coerce_indicators(indicator)
    country_segment, drop_aggregates = _resolve_country(country)
    query = _build_query(date, mrv, gapfill, freq)

    df = _fetch_indicators(inds, country_segment, query;
                           language = language, per_page = per_page)
    ncol(df) == 0 && return df   # no indicator was requested

    # With no rows the dates cannot reveal the frequency, so `freq` decides the
    # column type.
    df = _coerce_dates!(df, (nrow(df) == 0 && freq !== :annual) ? :date : date_as)

    # The country reference table identifies each row, supplies the real ISO-2
    # (the API's `country.id` is a WB internal code, not always real ISO-2),
    # marks the aggregates and carries the enrichment columns.
    cdf = countries(; language = language, cache = cache)
    df = _attach_countries(df, cdf; drop_aggregates = drop_aggregates,
                           include_unknown_regions = include_unknown_regions,
                           enrich = enrich)

    df = _reorder_columns(df)
    return wide ? _to_wide(df, inds) : df
end

_coerce_indicators(x::AbstractString) = [String(x)]
_coerce_indicators(x::AbstractVector) = String.(x)
_coerce_indicators(x) = throw(ArgumentError("indicator must be a String or Vector{<:AbstractString}"))

function _resolve_country(country)
    if country === :all
        return "all", false
    elseif country === :countries_only
        return "all", true
    elseif country isa Symbol
        return uppercase(String(country)), false
    elseif country isa AbstractString
        s = strip(country)
        return lowercase(s) == "all" ? "all" : uppercase(s), false
    elseif country isa AbstractVector
        return join(uppercase.(strip.(String.(country))), ";"), false
    else
        throw(ArgumentError("country must be a Symbol, String, or Vector"))
    end
end

function _build_query(date, mrv, gapfill, freq)
    q = Dict{String,Any}()
    if mrv !== nothing
        q["mrv"] = Int(mrv)
    elseif date !== nothing
        q["date"] = format_date(date, freq)
    end
    gapfill && (q["gapfill"] = "Y")
    if freq === :quarterly
        q["frequency"] = "Q"
    elseif freq === :monthly
        q["frequency"] = "M"
    elseif freq !== :annual
        throw(ArgumentError("freq must be :annual, :quarterly, or :monthly"))
    end
    return q
end

# ----- Fetching --------------------------------------------------------------

function _fetch_one(indicator::AbstractString, country_segment::AbstractString, query;
                    language::AbstractString, per_page::Integer)
    path = data_path(country_segment, indicator)
    url = build_url(path; query = query, language = language)
    rows, last_updated = paginated_get(url; per_page = per_page)
    return parse_observations(rows; last_updated = last_updated)
end

# One indicator is fetched in place; several are fetched concurrently and
# stacked in the order they were asked for. No indicators gives `DataFrame()`.
function _fetch_indicators(inds, country_segment, query; language, per_page)
    if length(inds) == 1
        return _fetch_one(inds[1], country_segment, query;
                          language = language, per_page = per_page)
    end
    tasks = [@async _fetch_one(id, country_segment, query;
                               language = language, per_page = per_page) for id in inds]
    frames = map(_fetch_task, tasks)
    return isempty(frames) ? DataFrame() : reduce(vcat, frames; cols = :union)
end

# `fetch` wraps a task's exception in `TaskFailedException`; rethrow the original.
function _fetch_task(t::Task)
    try
        return fetch(t)
    catch err
        throw(_unwrap_task_error(err))
    end
end

# ----- Dates -----------------------------------------------------------------

function _coerce_dates!(df::DataFrame, date_as::Symbol)
    parsed = parse_date.(df.date)
    # Mixed-frequency fan-out (e.g. annual + quarterly indicators) means we
    # can't pick a single column type. If frequencies disagree, coerce all to
    # `Date`. If `date_as=:date` was forced, ditto. Otherwise annual stays Int.
    freqs = unique(p[2] for p in parsed if p[2] !== :unknown)
    forced_date = date_as === :date
    coerce_to_date = forced_date || length(freqs) > 1 ||
                     (length(freqs) == 1 && first(freqs) !== :annual)
    if coerce_to_date
        col = Vector{Union{Date, Missing}}(undef, length(parsed))
        for (i, p) in pairs(parsed)
            col[i] = _to_anchor_date(p)
        end
        df.date = col
    else
        col = Vector{Union{Int, Missing}}(undef, length(parsed))
        for (i, p) in pairs(parsed)
            col[i] = _to_year_or_missing(p)
        end
        df.date = col
    end
    return df
end

_to_anchor_date(::Tuple{Missing, Symbol}) = missing
_to_anchor_date(p::Tuple{Int, Symbol}) = Date(p[1], 1, 1)
_to_anchor_date(p::Tuple{Date, Symbol}) = p[1]

_to_year_or_missing(::Tuple{Missing, Symbol}) = missing
_to_year_or_missing(p::Tuple{Int, Symbol}) = p[1]
_to_year_or_missing(p::Tuple{Date, Symbol}) = year(p[1])

# ----- Country identification, filtering and enrichment ----------------------
#
# Every step that needs the country table works from one thing: for each
# observation, the row of the country table it belongs to (0 if none). The ISO
# codes, the aggregate filter and the enrichment columns are all read off that
# row index, so they cannot disagree, the order of the observations is never
# disturbed, and a result with no rows gets exactly the same columns.

const _ENRICH_COLUMNS = (:region, :income_level, :lending_type, :capital_city)

"""
    _country_rows(iso3c, country_id, table_iso3c, table_iso2c) -> Vector{Int}

For each observation, the row of the country table it belongs to, or 0. A row
is matched on its `iso3c`. The API leaves `countryiso3code` blank for whole
sources (the Global Economic Monitor), and elsewhere for some countries and for
the income-group aggregates; such a row is matched on `country.id`, which holds
the country table's 2-letter code in most sources and the 3-letter code in
others.
"""
function _country_rows(iso3c::AbstractVector, country_id::AbstractVector,
                       table_iso3c::AbstractVector, table_iso2c::AbstractVector)
    by_iso3 = Dict{String, Int}()
    by_iso2 = Dict{String, Int}()
    for (j, (iso3, iso2)) in enumerate(zip(table_iso3c, table_iso2c))
        isempty(iso3) || get!(by_iso3, iso3, j)
        isempty(iso2) || get!(by_iso2, iso2, j)
    end
    rows = Vector{Int}(undef, length(iso3c))
    for (i, (iso3, id)) in enumerate(zip(iso3c, country_id))
        rows[i] = !isempty(iso3) ? get(by_iso3, iso3, 0) :
                  get(() -> get(by_iso3, id, 0), by_iso2, id)
    end
    return rows
end

# The ISO-3 code of each observation (a row without one of its own takes that of
# its country-table row) and whether the observation is kept.
function _identify(rows::Vector{Int}, iso3c::AbstractVector, table_iso3c::AbstractVector,
                   table_region_id::AbstractVector, drop_aggregates::Bool,
                   include_unknown_regions::Bool)
    codes = Vector{String}(undef, length(rows))
    keep = trues(length(rows))
    for (i, r) in enumerate(rows)
        codes[i] = r > 0 ? table_iso3c[r] : iso3c[i]
        # Aggregates are told by `region_id`: the `region` label is translated
        # when `language` is not English ("Agregados"), the id is always "NA".
        if drop_aggregates && !(r > 0 && table_region_id[r] != "NA")
            keep[i] = false
        elseif !include_unknown_regions && isempty(codes[i])
            keep[i] = false
        end
    end
    return codes, keep
end

# The real ISO-2 where the country table has one, else the API's own id.
_real_iso2c(rows::Vector{Int}, table_iso2c::AbstractVector, country_id::AbstractVector) =
    String[r > 0 && !isempty(table_iso2c[r]) ? table_iso2c[r] : id
           for (r, id) in zip(rows, country_id)]

# A country-table column read off for each observation; `missing` where the
# observation has no row in the table.
_take(column::AbstractVector, rows::Vector{Int}) =
    Union{Missing, eltype(column)}[r > 0 ? column[r] : missing for r in rows]

function _attach_countries(df::DataFrame, cdf::DataFrame; drop_aggregates::Bool,
                           include_unknown_regions::Bool, enrich::Bool)
    rows = _country_rows(df.iso3c, df.country_id, cdf.iso3c, cdf.iso2c)
    iso3c, keep = _identify(rows, df.iso3c, cdf.iso3c, cdf.region_id,
                            drop_aggregates, include_unknown_regions)
    out = df[keep, :]
    kept = rows[keep]
    out.iso3c = iso3c[keep]
    out.iso2c = _real_iso2c(kept, cdf.iso2c, out.country_id)
    if enrich
        for col in _ENRICH_COLUMNS
            out[!, col] = _take(cdf[!, col], kept)
        end
    end
    return out
end

# ----- Layout ----------------------------------------------------------------

const _CORE_OBS_COLUMNS = [:iso3c, :iso2c, :country, :indicator_id, :indicator,
                           :date, :value, :unit, :obs_status, :last_updated]

function _reorder_columns(df::DataFrame)
    available = propertynames(df)
    leading = [c for c in _CORE_OBS_COLUMNS if c in available]
    trailing = [c for c in available if !(c in leading)]
    return select(df, leading..., trailing...)
end

function _to_wide(df::DataFrame, inds)
    # Spec: pivot to (iso3c, iso2c, country, date) × indicator_id. Anything
    # else (region, income level, …) would explode the row count, so they are
    # dropped before pivoting.
    id_cols = Symbol[c for c in (:iso3c, :iso2c, :country, :date)
                     if c in propertynames(df)]
    if nrow(df) == 0
        # Nothing to pivot: keep the wide layout, one empty column per
        # requested indicator.
        out = select(df, id_cols)
        for id in inds
            out[!, id] = Union{Missing, Float64}[]
        end
        return out
    end
    return unstack(df, id_cols, :indicator_id, :value)
end
