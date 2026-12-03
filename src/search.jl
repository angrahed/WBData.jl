"""
    search_indicators(query; fields=[:indicator_id, :indicator, :source_note],
                      topic=nothing, source=nothing, case_sensitive=false,
                      language=default_language(), cache=true) -> DataFrame

Substring (or `Regex`) search over cached indicator metadata. Filter by topic
id/name and source id/name optionally.
"""
function search_indicators(query;
                           fields = [:indicator_id, :indicator, :source_note],
                           topic = nothing,
                           source = nothing,
                           case_sensitive::Bool = false,
                           language::AbstractString = default_language(),
                           cache::Bool = true)
    df = indicators(; language = language, cache = cache)
    matcher = _build_matcher(query, case_sensitive)
    keep = falses(nrow(df))
    for f in fields
        f in propertynames(df) || continue
        keep .|= matcher.(df[!, f])
    end
    df = df[keep, :]
    if topic !== nothing
        topic_str = string(topic)
        df = _is_id(topic) ?
             df[[topic_str in split(ids, ';') for ids in df.topic_ids], :] :
             df[occursin.(topic_str, df.topics), :]
    end
    if source !== nothing
        source_str = string(source)
        df = _is_id(source) ?
             df[df.source_id .== source_str, :] :
             df[occursin.(source_str, df.source), :]
    end
    return df
end

# An integer or all-digit filter is an id and must equal one id exactly (topic 1
# is not topic 10 or 11); any other string is matched against the names.
_is_id(x::Integer) = true
_is_id(x::AbstractString) = !isempty(x) && all(isdigit, x)
_is_id(x) = false

"""
    search_countries(query; fields=[:iso3c, :iso2c, :country, :capital_city],
                     case_sensitive=false, language=default_language(),
                     cache=true) -> DataFrame
"""
function search_countries(query;
                          fields = [:iso3c, :iso2c, :country, :capital_city],
                          case_sensitive::Bool = false,
                          language::AbstractString = default_language(),
                          cache::Bool = true)
    df = countries(; language = language, cache = cache)
    matcher = _build_matcher(query, case_sensitive)
    keep = falses(nrow(df))
    for f in fields
        f in propertynames(df) || continue
        keep .|= matcher.(df[!, f])
    end
    return df[keep, :]
end

function _build_matcher(query::Regex, _)
    return s -> occursin(query, s)
end

function _build_matcher(query::AbstractString, case_sensitive::Bool)
    if case_sensitive
        return s -> occursin(query, s)
    else
        q = lowercase(query)
        return s -> occursin(q, lowercase(s))
    end
end
