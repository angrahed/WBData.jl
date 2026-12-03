abstract type WBError <: Exception end

struct WBAPIError <: WBError
    code::String
    message::String
    url::String
end

Base.showerror(io::IO, e::WBAPIError) =
    print(io, "WBAPIError(code=", e.code, "): ", e.message, " [", e.url, "]")

struct WBNotFound <: WBError
    resource::String
    id::String
end

Base.showerror(io::IO, e::WBNotFound) =
    print(io, "WBNotFound: ", e.resource, " '", e.id, "' was not found")

struct WBNetworkError <: WBError
    cause::Exception
    url::String
    attempt::Int
end

Base.showerror(io::IO, e::WBNetworkError) =
    print(io, "WBNetworkError after ", e.attempt, " attempts on ", e.url, ": ", sprint(showerror, e.cause))

struct WBParseError <: WBError
    body::String
    url::String
end

function Base.showerror(io::IO, e::WBParseError)
    snippet = length(e.body) > 200 ? e.body[1:200] * "..." : e.body
    print(io, "WBParseError on ", e.url, ": ", snippet)
end

# `fetch` and `@sync` wrap an exception thrown inside a task. Unwrap to the
# original so callers can catch the typed `WBError` they were promised.
_unwrap_task_error(e::TaskFailedException) = _unwrap_task_error(e.task.exception)
_unwrap_task_error(e::CompositeException) = _unwrap_task_error(first(e.exceptions))
_unwrap_task_error(e) = e
