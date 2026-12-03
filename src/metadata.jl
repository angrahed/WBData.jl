function _metadata_endpoint(path::AbstractString, parser::Function, key::AbstractString;
                            language::AbstractString = default_language(),
                            cache::Bool = true)
    full_key = string(key, "_", language)
    # Hand out a copy: the cached table is shared by every later call (and by
    # `data()`), so a caller mutating the result must not change it.
    if cache
        cached = cache_get(full_key)
        cached === nothing || return copy(cached)
    end
    url = build_url(path; language = language)
    rows, _ = paginated_get(url)
    df = parser(rows)
    cache || return df
    cache_put!(full_key, df)
    return copy(df)
end

"""
    countries(; language=default_language(), cache=true) -> DataFrame
"""
countries(; language = default_language(), cache::Bool = true) =
    _metadata_endpoint(countries_path(), parse_countries, "countries"; language, cache)

"""
    indicators(; language=default_language(), cache=true) -> DataFrame
"""
indicators(; language = default_language(), cache::Bool = true) =
    _metadata_endpoint(indicators_path(), parse_indicators, "indicators"; language, cache)

"""
    topics(; language=default_language(), cache=true) -> DataFrame
"""
topics(; language = default_language(), cache::Bool = true) =
    _metadata_endpoint(topics_path(), parse_topics, "topics"; language, cache)

"""
    sources(; language=default_language(), cache=true) -> DataFrame
"""
sources(; language = default_language(), cache::Bool = true) =
    _metadata_endpoint(sources_path(), parse_sources, "sources"; language, cache)

"""
    regions(; language=default_language(), cache=true) -> DataFrame
"""
regions(; language = default_language(), cache::Bool = true) =
    _metadata_endpoint(regions_path(), parse_regions, "regions"; language, cache)

"""
    income_levels(; language=default_language(), cache=true) -> DataFrame
"""
income_levels(; language = default_language(), cache::Bool = true) =
    _metadata_endpoint(income_levels_path(), parse_income_levels, "income_levels"; language, cache)

"""
    lending_types(; language=default_language(), cache=true) -> DataFrame
"""
lending_types(; language = default_language(), cache::Bool = true) =
    _metadata_endpoint(lending_types_path(), parse_lending_types, "lending_types"; language, cache)

"""
    languages() -> DataFrame

List the languages the API can serve content in.
"""
function languages()
    url = build_url(languages_path(); language = "en")
    rows, _ = paginated_get(url)
    return parse_languages(rows)
end
