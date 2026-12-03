struct DR
    status::Int
    body::String
end

@testset "data()" begin
    WBData.clear_cache!()

    function fetcher(url)
        if occursin("/country?", url) || occursin("/country?format", url) ||
           occursin("/v2/en/country?", url)
            return DR(200, read_fixture("countries_sample.json"))
        elseif occursin("/indicator/SP.POP.TOTL", url)
            return DR(200, read_fixture("observations_sample.json"))
        end
        return DR(404, "")
    end
    WBData.set_fetcher!(fetcher)

    df = WBData.data("SP.POP.TOTL"; country = ["USA", "FRA"], date = 2020:2021,
                     enrich = true, cache = false)
    @test nrow(df) == 4
    @test "USA" in df.iso3c
    @test eltype(df.date) == Union{Missing, Int}
    @test "region" in names(df)
    # iso2c is the real ISO-2 from country metadata.
    usa_row = df[df.iso3c .== "USA", :iso2c]
    @test "US" in usa_row
    # last_updated is populated from page meta.
    @test "last_updated" in names(df)
    @test all(df.last_updated .== "2024-09-19")

    # Wide pivot keeps only (iso3c, iso2c, country, date) as id columns.
    dfw = WBData.data("SP.POP.TOTL"; country = ["USA", "FRA"], date = 2020:2021,
                      wide = true, enrich = true, cache = false)
    @test "SP.POP.TOTL" in names(dfw)
    @test issubset(["iso3c", "iso2c", "country", "date"], names(dfw))
    @test !("region" in names(dfw))
    @test !("last_updated" in names(dfw))
    # No row blowup: still one row per (iso3c, year).
    @test nrow(dfw) == 4

    # Multi-indicator fan-out.
    multi_fetcher = function(url)
        if occursin("/country?", url)
            return DR(200, read_fixture("countries_sample.json"))
        end
        return DR(200, read_fixture("observations_sample.json"))
    end
    WBData.set_fetcher!(multi_fetcher)
    df2 = WBData.data(["SP.POP.TOTL", "NY.GDP.MKTP.CD"];
                      country = ["USA"], date = 2020, enrich = false, cache = false)
    @test nrow(df2) == 8

    # Default `country=:countries_only` filters out aggregates (WLD).
    WBData.set_fetcher!(fetcher)
    df3 = WBData.data("SP.POP.TOTL"; date = 2020:2021, cache = false)
    @test !("WLD" in df3.iso3c)
    WBData.clear_fetcher!()
    WBData.clear_cache!()
end

@testset "data() frequency URL" begin
    captured_urls = String[]
    WBData.set_fetcher!(function(url)
        push!(captured_urls, url)
        return DR(200, read_fixture("observations_sample.json"))
    end)
    WBData.data("SP.POP.TOTL"; country = "USA", date = 2010:2020,
                freq = :quarterly, enrich = false, cache = false)
    @test any(occursin("date=2010Q1%3A2020Q4", u) for u in captured_urls)
    @test any(occursin("frequency=Q", u) for u in captured_urls)

    empty!(captured_urls)
    WBData.data("SP.POP.TOTL"; country = "USA", date = 2010:2020,
                freq = :monthly, enrich = false, cache = false)
    @test any(occursin("date=2010M01%3A2020M12", u) for u in captured_urls)
    @test any(occursin("frequency=M", u) for u in captured_urls)
    WBData.clear_fetcher!()
end
