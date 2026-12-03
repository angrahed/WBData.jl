struct SR
    status::Int
    body::String
end

@testset "search" begin
    WBData.clear_cache!()
    WBData.set_fetcher!(_ -> SR(200, read_fixture("indicators_sample.json")))

    # Substring, case-insensitive default.
    res = WBData.search_indicators("population")
    @test nrow(res) == 1
    @test res[1, :indicator_id] == "SP.POP.TOTL"

    # Regex search.
    res2 = WBData.search_indicators(r"^NY\.")
    @test nrow(res2) == 1
    @test res2[1, :indicator_id] == "NY.GDP.MKTP.CD"

    # Case-sensitive miss.
    res3 = WBData.search_indicators("POPULATION"; case_sensitive = true)
    @test nrow(res3) == 0

    WBData.clear_fetcher!()
    WBData.clear_cache!()

    # Country search.
    WBData.set_fetcher!(_ -> SR(200, read_fixture("countries_sample.json")))
    cres = WBData.search_countries("franc")
    @test nrow(cres) == 1
    @test cres[1, :iso3c] == "FRA"
    WBData.clear_fetcher!()
    WBData.clear_cache!()
end
