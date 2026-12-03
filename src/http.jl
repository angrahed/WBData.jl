# Tests inject an alternative fetcher to avoid hitting the network. The fetcher
# takes a URL and returns either an HTTP.Response-like object exposing
# `.status` and `.body`, or a `(status::Int, body::Union{String,Vector{UInt8}})`
# tuple. Typed `Union{Nothing, Function}` avoids dynamic dispatch on the hot
# path; production calls go straight to `HTTP.get`.
const _FETCHER = Ref{Union{Nothing, Function}}(nothing)

set_fetcher!(f) = (_FETCHER[] = f)
clear_fetcher!() = (_FETCHER[] = nothing)

# Cap on simultaneous open HTTP connections to the API. Eight is enough for
# multi-page fan-out without hammering the server.
const _CONNECTION_LIMIT = Base.Semaphore(8)

function _do_get(url::AbstractString)
    f = _FETCHER[]
    if f !== nothing
        return f(url)
    end
    return Base.acquire(_CONNECTION_LIMIT) do
        HTTP.get(url;
                 headers = ["User-Agent" => user_agent(), "Accept" => "application/json"],
                 readtimeout = timeout(),
                 connect_timeout = timeout(),
                 retry = false,
                 status_exception = false)
    end
end

_status(r) = hasproperty(r, :status) ? r.status : r[1]
_body(r)   = hasproperty(r, :body)   ? r.body   : r[2]

"""
    http_get_page(url; page=1, per_page=10_000) -> (meta::PageMeta, data::Vector)

Fetch one page of a paginated endpoint, parse JSON, detect the World-Bank
"error in 200" pattern, and return the meta header plus the data array.
"""
function http_get_page(url::AbstractString; page::Integer = 1, per_page::Integer = 10_000)
    paged_url = _add_paging(url, page, per_page)
    status, body = _request_with_retry(paged_url)
    parsed = _parse_body(body, paged_url)
    return _split_meta_data(parsed, paged_url)
end

function _add_paging(url, page, per_page)
    sep = occursin('?', url) ? '&' : '?'
    return string(url, sep, "page=", page, "&per_page=", per_page)
end

# A response whose status says "try again": any 5xx, 408 (request timeout) or
# 429 (too many requests). Other 4xx statuses are the caller's mistake and fail
# at once.
struct _TransientStatus <: Exception
    status::Int
    url::String
end
Base.showerror(io::IO, e::_TransientStatus) = print(io, "HTTP ", e.status, " from ", e.url)

_is_transient_status(status::Integer) = status >= 500 || status == 408 || status == 429

# An exception worth another attempt: a transport failure. Ctrl-C, a malformed
# URL or a bug must surface at once, as themselves.
_is_retryable(err) = err isa HTTP.Exceptions.HTTPError || err isa Base.IOError ||
                     err isa EOFError

"""
    _request_with_retry(url; max_attempts=3) -> (status, body)

GET `url`, trying again after a transport failure or a transient status, with
a jittered exponential pause between attempts. A deterministic client error
throws `WBAPIError` at once; when the attempts run out, `WBNetworkError`
carries the last failure.
"""
function _request_with_retry(url; max_attempts::Int = 3)
    failure = nothing
    for attempt in 1:max_attempts
        response = try
            _do_get(url)
        catch err
            _is_retryable(err) || rethrow()
            failure = err
            nothing
        end
        if response !== nothing
            status = Int(_status(response))
            status < 400 && return status, _body(response)
            _is_transient_status(status) ||
                throw(WBAPIError(string(status), "HTTP $status", url))
            failure = _TransientStatus(status, String(url))
        end
        attempt < max_attempts && _sleep_backoff(attempt)
    end
    throw(WBNetworkError(something(failure, ErrorException("no attempt was made")),
                         url, max_attempts))
end

const _BACKOFF_BASE = Ref{Float64}(1.0)

function _sleep_backoff(attempt)
    base = _BACKOFF_BASE[]
    base <= 0 && return
    # Simple jittered exponential backoff: 0.5x..1.0x of the nominal delay.
    nominal = base * 2.0 ^ (attempt - 1)
    sleep(nominal * (0.5 + 0.5 * rand()))
end

function _parse_body(body, url)
    raw = body isa AbstractString ? body : String(body)
    try
        return JSON3.read(raw)
    catch
        throw(WBParseError(raw, url))
    end
end

# Map well-known WB error codes to typed exceptions. Code "120" is "Invalid
# value", which the API uses to signal an unknown country, indicator, or
# parameter value. Surface that as `WBNotFound` so callers can dispatch on it.
function _wb_error(m::JSON3.Object, url)
    code = String(get(m, :id, ""))
    key = String(get(m, :key, ""))
    val = String(get(m, :value, ""))
    msg = key == "" ? val : string(key, ": ", val)
    if code == "120" || lowercase(key) == "invalid value"
        # Try to surface the specific id from the URL path.
        id = _resource_id_from_url(url)
        return WBNotFound(_resource_kind_from_url(url), id)
    end
    # Code "175": "The indicator was not found. It may have been deleted or archived."
    if code == "175"
        return WBNotFound("indicator", _url_segment_after(url, "indicator"))
    end
    return WBAPIError(code, msg, url)
end

function _url_segment_after(url::AbstractString, marker::AbstractString)
    parts = split(first(split(url, '?')), '/')
    i = findlast(==(marker), parts)
    (i === nothing || i == lastindex(parts)) && return ""
    return String(parts[i + 1])
end

# On a data URL (…/country/X/indicator/Y) the API's "Invalid value" does not say
# whether X or Y is wrong, unless X is "all", which is always valid.
function _ambiguous_data_url(url::AbstractString)
    country = _url_segment_after(url, "country")
    indicator = _url_segment_after(url, "indicator")
    return !isempty(country) && !isempty(indicator) && lowercase(country) != "all"
end

function _resource_id_from_url(url::AbstractString)
    # …/v2/<lang>/country/X/indicator/Y?...  → returns Y if X is "all", else "X/Y"
    # …/v2/<lang>/indicator/Y?...            → returns Y
    if _ambiguous_data_url(url)
        return string(_url_segment_after(url, "country"), "/",
                      _url_segment_after(url, "indicator"))
    end
    path = first(split(url, '?'))
    parts = split(path, '/')
    for marker in ("indicator", "country", "topic", "source", "region",
                   "incomelevel", "lendingtype")
        i = findlast(==(marker), parts)
        i === nothing && continue
        i < lastindex(parts) || continue
        return String(parts[i + 1])
    end
    return ""
end

function _resource_kind_from_url(url::AbstractString)
    _ambiguous_data_url(url) && return "country or indicator"
    path = first(split(url, '?'))
    occursin("/indicator/", path) && return "indicator"
    occursin("/country/", path) && return "country"
    occursin("/topic/", path) && return "topic"
    occursin("/source/", path) && return "source"
    occursin("/region/", path) && return "region"
    occursin("/incomelevel/", path) && return "income_level"
    occursin("/lendingtype/", path) && return "lending_type"
    return "resource"
end

function _split_meta_data(parsed, url)
    if !(parsed isa AbstractVector || parsed isa JSON3.Array)
        throw(WBParseError(string(parsed), url))
    end
    if length(parsed) == 1
        first = parsed[1]
        if first isa JSON3.Object && haskey(first, :message)
            msgs = first.message
            if msgs isa JSON3.Array && !isempty(msgs)
                throw(_wb_error(msgs[1], url))
            end
            throw(WBAPIError("", "unspecified API error", url))
        end
        if first isa JSON3.Array
            return _empty_meta(), collect(first)
        end
        throw(WBParseError(string(parsed), url))
    end
    if length(parsed) < 2
        throw(WBParseError(string(parsed), url))
    end
    meta = _to_page_meta(parsed[1])
    data = parsed[2] === nothing ? Any[] : collect(parsed[2])
    return meta, data
end

# Coerce numeric meta fields uniformly. The API has been observed to return
# `null`, integers, or stringified integers depending on the endpoint and
# whether results are empty; treat them all the same.
function _meta_int(m, key::Symbol, default::Int)
    v = try
        get(m, key, nothing)
    catch
        return default
    end
    v === nothing && return default
    v isa Integer && return Int(v)
    v isa Number && return Int(v)
    if v isa AbstractString
        s = strip(v)
        (isempty(s) || s in ("null", "Null", "NULL")) && return default
        parsed = tryparse(Int, s)
        return parsed === nothing ? default : parsed
    end
    return default
end

function _to_page_meta(m)
    if !(m isa JSON3.Object || m isa AbstractDict)
        return _empty_meta()
    end
    return PageMeta(
        _meta_int(m, :page, 1),
        _meta_int(m, :pages, 1),
        _meta_int(m, :per_page, 0),
        _meta_int(m, :total, 0),
        _strornothing(_safe_meta(m, :sourceid)),
        _strornothing(_safe_meta(m, :lastupdated)),
    )
end

function _safe_meta(m, k)
    try
        get(m, k, nothing)
    catch
        nothing
    end
end

_strornothing(::Nothing) = nothing
function _strornothing(x)
    s = string(x)
    return (isempty(s) || s in ("null", "Null", "NULL")) ? nothing : s
end

_empty_meta() = PageMeta(1, 1, 0, 0, nothing, nothing)
