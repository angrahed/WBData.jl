# Metadata cache: one file per table in the Scratch directory, with a copy in
# memory for the session.
#
# An entry records when its table was fetched and nothing else. Whether it is
# still fresh is decided each time it is read, against the TTL then in force
# (`CACHE_TTL[]`), so `set_cache_ttl!` governs entries cached earlier as well.

struct CachedTable
    fetched_at::DateTime
    payload::Any
end

function _cache_path(key::AbstractString)
    return joinpath(CACHE_DIR[], key * ".jls")
end

# Adding the period to the timestamp works for calendar periods (`Month`,
# `Year`), which cannot be compared with an elapsed time.
_is_fresh(entry::CachedTable) = now() <= entry.fetched_at + CACHE_TTL[]

# Read one cache file. Anything that is not a readable entry (a file written by
# another Julia or package version, a half-written file, the pre-`CachedTable`
# layout) is treated as absent; the caller refetches and overwrites it.
function _read_entry(path::AbstractString)
    entry = try
        deserialize(path)
    catch
        return nothing
    end
    return entry isa CachedTable ? entry : nothing
end

function cache_get(key::AbstractString)
    entry = get(CACHE, key, nothing)
    if entry === nothing || !_is_fresh(entry)
        # Nothing fresh in memory; another session may have written the file since.
        delete!(CACHE, key)
        path = _cache_path(key)
        isfile(path) || return nothing
        entry = _read_entry(path)
        (entry === nothing || !_is_fresh(entry)) && return nothing
        CACHE[key] = entry
    end
    return entry.payload
end

function cache_put!(key::AbstractString, payload)
    entry = CachedTable(now(), payload)
    CACHE[key] = entry
    # Write to a temporary file and rename it into place, so that a reader in
    # another session never sees a half-written entry.
    try
        tmp, io = mktemp(CACHE_DIR[])
        try
            serialize(io, entry)
        finally
            close(io)
        end
        mv(tmp, _cache_path(key); force = true)
    catch err
        @debug "WBData: failed to write cache" key err
    end
    return payload
end

"""
    clear_cache!()

Delete every cached metadata entry on disk and in memory.
"""
function clear_cache!()
    empty!(CACHE)
    isdir(CACHE_DIR[]) || return 0
    n = 0
    for f in readdir(CACHE_DIR[]; join = true)
        endswith(f, ".jls") || continue
        rm(f; force = true)
        n += 1
    end
    return n
end

"""
    clear_cache!(key::AbstractString)

Delete a single cache entry (e.g. `clear_cache!("indicators_en")`).
"""
function clear_cache!(key::AbstractString)
    delete!(CACHE, key)
    path = _cache_path(key)
    isfile(path) && rm(path; force = true)
    return nothing
end

"""
    cache_info() -> DataFrame

Return a table of cached entries with size and age. `ttl_seconds` is the TTL
currently in force, which applies to every entry.
"""
function cache_info()
    keys_ = String[]
    fetched = DateTime[]
    ttl_secs = Int[]
    sizes = Int[]
    if isdir(CACHE_DIR[])
        for f in readdir(CACHE_DIR[]; join = true)
            endswith(f, ".jls") || continue
            entry = _read_entry(f)
            entry === nothing && continue
            push!(keys_, splitext(basename(f))[1])
            push!(fetched, entry.fetched_at)
            push!(ttl_secs, Dates.value(entry.fetched_at + CACHE_TTL[] - entry.fetched_at) ÷ 1000)
            push!(sizes, filesize(f))
        end
    end
    return DataFrame(key = keys_, fetched_at = fetched,
                     ttl_seconds = ttl_secs, size_bytes = sizes)
end

"""
    set_cache_ttl!(period::Period)

Set the TTL for cached metadata (default `Day(7)`). Any `Period` works, and the
new TTL applies to entries already cached as well as to new ones.
"""
function set_cache_ttl!(p::Period)
    CACHE_TTL[] = p
    return p
end
