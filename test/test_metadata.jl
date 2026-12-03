struct FR
    status::Int
    body::String
end

@testset "metadata" begin
    WBData.clear_cache!()

    # countries() roundtrips through the fetcher.
    WBData.set_fetcher!(_ -> FR(200, read_fixture("countries_sample.json")))
    cdf = WBData.countries(; cache = false)
    @test "United States" in cdf.country
    @test "World" in cdf.country
    WBData.clear_fetcher!()

    # indicators() with caching: first call hits the fetcher, second uses cache.
    calls = Ref(0)
    WBData.set_fetcher!(function(_)
        calls[] += 1
        FR(200, read_fixture("indicators_sample.json"))
    end)
    df1 = WBData.indicators(; cache = true)
    df2 = WBData.indicators(; cache = true)
    @test calls[] == 1
    @test df1 == df2
    WBData.clear_fetcher!()
    WBData.clear_cache!()
end
