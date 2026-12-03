"""
    build_url(path; query=Dict(), language=default_language(), base=base_url())

Build a full World Bank v2 URL with `format=json` and an optional language path
prefix. `path` should not start with a slash.
"""
function build_url(path::AbstractString;
                   query::AbstractDict = Dict{String,Any}(),
                   language::AbstractString = default_language(),
                   base::AbstractString = base_url())
    lang = _validate_language(language)
    q = Dict{String,Any}("format" => "json")
    for (k, v) in query
        q[String(k)] = v
    end
    full_path = "$(base)/$(lang)/$(strip(path, '/'))"
    return string(full_path, "?", encode_query(q))
end

# Sort keys so URLs are deterministic: helpful for HTTP caches and for tests.
function encode_query(q::AbstractDict)
    parts = String[]
    keys_sorted = sort!(collect(keys(q)))
    for k in keys_sorted
        v = q[k]
        v === nothing && continue
        push!(parts, string(HTTP.escapeuri(String(k)), "=", HTTP.escapeuri(string(v))))
    end
    return join(parts, "&")
end

# Languages on the WB API are short ASCII codes (en, es, fr, ar, zh, …). Reject
# anything obviously malformed before it produces a 404 from the server.
const _LANG_RE = r"^[A-Za-z]{2,3}(-[A-Za-z]{2,4})?$"

function _validate_language(lang::AbstractString)
    isempty(lang) && throw(ArgumentError("language must be a non-empty ASCII code (e.g. \"en\")"))
    # Validate the raw string, not a stripped copy: trailing whitespace would
    # produce a malformed URL and a confusing 404 from the server.
    occursin(_LANG_RE, lang) ||
        throw(ArgumentError("language code '$(lang)' is not valid; expected something like \"en\""))
    return lowercase(String(lang))
end

countries_path() = "country"
indicators_path() = "indicator"
topics_path() = "topic"
sources_path() = "source"
regions_path() = "region"
income_levels_path() = "incomelevel"
lending_types_path() = "lendingtype"
languages_path() = "languages"

function data_path(countries::AbstractString, indicator::AbstractString)
    # `country=all` is a path segment; do not URL-encode it. Likewise, semicolon
    # separators must remain literal to express multi-country queries.
    return "country/$(countries)/indicator/$(indicator)"
end
