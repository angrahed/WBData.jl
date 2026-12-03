const DEFAULT_BASE_URL = "https://api.worldbank.org/v2"

const _DEFAULT_LANGUAGE = Ref{String}(@load_preference("language", "en"))
const _USER_AGENT = Ref{String}(@load_preference("user_agent",
    "WBData.jl (https://github.com/angrahed/WBData.jl)"))
const _TIMEOUT = Ref{Int}(@load_preference("timeout", 30))

base_url() = DEFAULT_BASE_URL
default_language() = _DEFAULT_LANGUAGE[]
user_agent() = _USER_AGENT[]
timeout() = _TIMEOUT[]

"""
    set_default_language!(lang::AbstractString)

Persist the default API language (e.g. `"en"`, `"es"`, `"fr"`).
"""
function set_default_language!(lang::AbstractString)
    @set_preferences!("language" => String(lang))
    _DEFAULT_LANGUAGE[] = String(lang)
    return lang
end

"""
    set_user_agent!(ua::AbstractString)

Set a custom `User-Agent` header for outbound requests.
"""
function set_user_agent!(ua::AbstractString)
    @set_preferences!("user_agent" => String(ua))
    _USER_AGENT[] = String(ua)
    return ua
end

"""
    set_timeout!(seconds::Integer)

Set the per-request timeout in seconds (default 30).
"""
function set_timeout!(seconds::Integer)
    seconds > 0 || throw(ArgumentError("timeout must be positive"))
    @set_preferences!("timeout" => Int(seconds))
    _TIMEOUT[] = Int(seconds)
    return seconds
end
