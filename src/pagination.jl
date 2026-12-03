"""
    paginated_get(url; per_page=10_000) -> (rows::Vector, last_updated)

Fetch every page of a paginated World Bank endpoint. The first page is fetched
sequentially to discover `pages`; the remainder are fanned out concurrently
via `@async` (network-bound work, no threads required). The returned vector
preserves page order. The page-meta `lastupdated` field is returned alongside
so callers that need it (e.g. observation parsing) don't have to discard the
meta.
"""
function paginated_get(url::AbstractString; per_page::Integer = 10_000)
    first_meta, first_data = http_get_page(url; page = 1, per_page = per_page)
    n_pages = first_meta.pages
    last_updated = something(first_meta.lastupdated, "")

    if n_pages <= 1
        return first_data, last_updated
    end

    # Pre-allocate the output and write each page's slice into its own range.
    # If a page errors we tag the WBPageError onto the failing page number so
    # users see "page 7 of 11 failed" instead of an opaque rethrow.
    pages = Vector{Vector{Any}}(undef, n_pages)
    pages[1] = first_data

    try
        @sync for p in 2:n_pages
            @async begin
                try
                    _, d = http_get_page(url; page = p, per_page = per_page)
                    pages[p] = d
                catch err
                    # Wrap with page context so debugging is possible.
                    throw(WBPageError(p, n_pages, url, err))
                end
            end
        end
    catch err
        throw(_unwrap_task_error(err))
    end

    total = sum(length, pages)
    out = Vector{Any}(undef, total)
    pos = 1
    for chunk in pages
        n = length(chunk)
        @inbounds for j in 1:n
            out[pos + j - 1] = chunk[j]
        end
        pos += n
    end
    return out, last_updated
end

"""
    paginated_get_data(url; per_page=10_000) -> Vector

Convenience wrapper for callers that don't need the page-meta `lastupdated`.
"""
paginated_get_data(url::AbstractString; per_page::Integer = 10_000) =
    first(paginated_get(url; per_page = per_page))

struct WBPageError <: WBError
    page::Int
    pages::Int
    url::String
    cause::Exception
end

Base.showerror(io::IO, e::WBPageError) = print(io,
    "WBPageError on page ", e.page, " of ", e.pages, " (", e.url, "): ",
    sprint(showerror, e.cause))
