@testset "cache" begin
    WBData.clear_cache!()

    df = DataFrame(a = 1:3, b = ["x", "y", "z"])
    WBData.cache_put!("test_key", df)
    @test WBData.cache_get("test_key") == df

    info = WBData.cache_info()
    @test "test_key" in info.key

    saved_ttl = WBData.CACHE_TTL[]
    try
        # TTL expiry: stale entry should not be returned. The TTL in force
        # when the entry is read decides, so shortening it expires an entry
        # that was cached under the longer one.
        WBData.cache_put!("stale", df)
        WBData.set_cache_ttl!(Millisecond(0))
        sleep(0.05)
        @test WBData.cache_get("stale") === nothing

        # A calendar TTL (Month, Year) works, in memory and from disk.
        WBData.set_cache_ttl!(Month(1))
        WBData.cache_put!("monthly", df)
        @test WBData.cache_get("monthly") == df
        empty!(WBData.CACHE)
        @test WBData.cache_get("monthly") == df
        @test "monthly" in WBData.cache_info().key
    finally
        WBData.set_cache_ttl!(saved_ttl)
    end

    # An entry records when it was fetched and nothing else.
    @test fieldnames(WBData.CachedTable) == (:fetched_at, :payload)

    # A file that is not a readable entry is treated as absent, never as data:
    # garbage, or some other serialized object (such as an entry in an older
    # layout).
    write(WBData._cache_path("garbage"), "not a cache entry")
    @test WBData.cache_get("garbage") === nothing
    open(io -> WBData.serialize(io, (now(), Day(7), df)), WBData._cache_path("foreign"), "w")
    @test WBData.cache_get("foreign") === nothing
    @test !("foreign" in WBData.cache_info().key)

    # An entry gone stale in memory is looked up on disk again, where another
    # session may have refreshed it.
    WBData.cache_put!("shared", df)
    WBData.CACHE["shared"] = WBData.CachedTable(now() - Day(30), DataFrame())
    @test WBData.cache_get("shared") == df

    # Entries are written to a temporary file and renamed into place: nothing
    # but `.jls` files is left in the cache directory.
    @test all(endswith(".jls"), readdir(WBData.CACHE_DIR[]))

    # clear_cache! removes everything.
    WBData.cache_put!("x1", df)
    WBData.cache_put!("x2", df)
    n = WBData.clear_cache!()
    @test n >= 2
    @test WBData.cache_get("x1") === nothing
end
