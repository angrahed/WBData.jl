struct FX
    status::Int
    body::String
end

@testset "iso2c uses real ISO-2 from country metadata" begin
    WBData.clear_cache!()
    WBData.set_fetcher!(function(url)
        if occursin("/v2/en/country?", url)
            return FX(200, read_fixture("countries_with_kosovo.json"))
        end
        return FX(200, read_fixture("observations_kosovo.json"))
    end)
    df = WBData.data("SP.POP.TOTL"; country = "XKX", date = 2021,
                     enrich = false, cache = false)
    # WB observations endpoint reports country.id="KV" for Kosovo, but the real
    # ISO-2 is XK. The data() pipeline should attach the real iso2c.
    @test "XK" in df.iso2c
    @test !("KV" in df.iso2c)
    WBData.clear_fetcher!()
    WBData.clear_cache!()
end

@testset "page meta tolerates null fields" begin
    WBData.set_fetcher!(_ -> FX(200, read_fixture("observations_empty_null_meta.json")))
    meta, data = WBData.http_get_page("http://x")
    @test data == []
    @test meta.pages == 1
    @test meta.total == 0
    WBData.clear_fetcher!()
end

@testset "mixed-frequency fan-out coerces date to Date" begin
    fx = function(url)
        if occursin("/v2/en/country?", url)
            return FX(200, read_fixture("countries_sample.json"))
        elseif occursin("/indicator/DPANUSSPB", url)
            return FX(200, read_fixture("observations_quarterly.json"))
        else
            return FX(200, read_fixture("observations_sample.json"))
        end
    end
    WBData.set_fetcher!(fx)
    df = WBData.data(["SP.POP.TOTL", "DPANUSSPB"]; country = "USA",
                     date = 2020:2020, enrich = false, cache = false)
    @test eltype(df.date) == Union{Missing, Date}
    @test Date(2020, 1, 1) in df.date
    WBData.clear_fetcher!()
    WBData.clear_cache!()
end

@testset "language validation" begin
    @test_throws ArgumentError WBData.build_url("country"; language = "")
    @test_throws ArgumentError WBData.build_url("country"; language = "en ")
    @test_throws ArgumentError WBData.build_url("country"; language = "english")
    @test occursin("/v2/en/country", WBData.build_url("country"; language = "en"))
    @test occursin("/v2/zh/country", WBData.build_url("country"; language = "ZH"))
end

@testset "encode_query is deterministic" begin
    u1 = WBData.build_url("country"; query = Dict("date" => "2020", "mrv" => 5), language = "en")
    u2 = WBData.build_url("country"; query = Dict("mrv" => 5, "date" => "2020"), language = "en")
    @test u1 == u2
end

@testset "frequency URL building" begin
    u = WBData.format_date(2010:2020, :quarterly)
    @test u == "2010Q1:2020Q4"
    u = WBData.format_date(2010:2020, :monthly)
    @test u == "2010M01:2020M12"
    u = WBData.format_date(2010:2020, :annual)
    @test u == "2010:2020"
end

@testset "observations with null date row" begin
    json = JSON3.read(read_fixture("observations_with_null_date.json"))
    odf = WBData.parse_observations(json[2])
    @test nrow(odf) == 2
    # _coerce_dates! is invoked from data(); call it directly here.
    df = WBData._coerce_dates!(odf, :auto)
    @test ismissing(df.date[1])
    @test df.date[2] == 2021
end

@testset "wide pivot rejects enrichment columns" begin
    WBData.clear_cache!()
    WBData.set_fetcher!(function(url)
        if occursin("/v2/en/country?", url)
            return FX(200, read_fixture("countries_sample.json"))
        end
        return FX(200, read_fixture("observations_sample.json"))
    end)
    dfw = WBData.data("SP.POP.TOTL"; country = ["USA", "FRA"], date = 2020:2021,
                      wide = true, enrich = true, cache = false)
    @test sort(intersect(names(dfw), ["iso3c", "iso2c", "country", "date"])) ==
          ["country", "date", "iso2c", "iso3c"]
    @test "SP.POP.TOTL" in names(dfw)
    @test !("region" in names(dfw))
    @test nrow(dfw) == 4
    WBData.clear_fetcher!()
    WBData.clear_cache!()
end

@testset "WBNotFound thrown on WB code 120" begin
    WBData.set_fetcher!(_ -> FX(200, read_fixture("error_invalid.json")))
    err = nothing
    try
        WBData.http_get_page("https://api.worldbank.org/v2/en/country/all/indicator/NOPE")
    catch e
        err = e
    end
    @test err isa WBData.WBNotFound
    @test err.id == "NOPE"
    WBData.clear_fetcher!()
end

@testset "blank countryiso3code is filled from country.id" begin
    WBData.clear_cache!()
    WBData.set_fetcher!(function(url)
        if occursin("/v2/en/country?", url)
            return FX(200, read_fixture("countries_sample.json"))
        end
        return FX(200, read_fixture("observations_blank_iso3.json"))
    end)
    # No row carries a countryiso3code. country.id is "USA" (3-letter, as in
    # the Global Economic Monitor), "FR" and "1W" (2-letter); the fourth row
    # has no id either.
    df = WBData.data("DPANUSSPB"; country = :all, cache = false)
    @test sort(df.iso3c) == ["FRA", "USA", "WLD"]
    @test Dict(zip(df.iso3c, df.iso2c)) == Dict("USA" => "US", "FRA" => "FR", "WLD" => "1W")
    @test Dict(zip(df.iso3c, df.value)) == Dict("USA" => 1.0, "FRA" => 2.0, "WLD" => 3.0)
    @test isequal(df[df.iso3c .== "USA", :region], ["North America"])
    # Default: real countries only.
    df2 = WBData.data("DPANUSSPB"; cache = false)
    @test sort(df2.iso3c) == ["FRA", "USA"]
    # The row that cannot be identified is kept only on request.
    df3 = WBData.data("DPANUSSPB"; country = :all, include_unknown_regions = true,
                      cache = false)
    @test nrow(df3) == 4
    @test count(isempty, df3.iso3c) == 1
    WBData.clear_fetcher!()
    WBData.clear_cache!()
end

@testset "rows keep the API's order, enriched or not" begin
    WBData.clear_cache!()
    WBData.set_fetcher!(function(url)
        if occursin("/v2/en/country?", url)
            return FX(200, read_fixture("countries_sample.json"))
        end
        return FX(200, read_fixture("observations_unknown_iso3.json"))
    end)
    # ZZZ and YYY are not in the country table. The enrichment join used to move
    # such rows to the end, so the order depended on `enrich`.
    df = WBData.data("X"; country = :all, cache = false)
    @test df.iso3c == ["ZZZ", "USA", "YYY", "FRA"]
    @test df.value == [1.0, 2.0, 3.0, 4.0]
    @test isequal(df.region, [missing, "North America", missing, "Europe & Central Asia"])
    # Where the country table has no ISO-2, the API's own id stands in.
    @test df.iso2c == ["ZZ", "US", "YY", "FR"]
    plain = WBData.data("X"; country = :all, cache = false, enrich = false)
    @test plain.iso3c == df.iso3c
    @test !("region" in names(plain))
    # `:countries_only` keeps only rows the table knows as countries.
    @test WBData.data("X"; cache = false).iso3c == ["USA", "FRA"]
    WBData.clear_fetcher!()
    WBData.clear_cache!()
end

@testset "aggregates are dropped whatever the language" begin
    WBData.clear_cache!()
    WBData.set_fetcher!(function(url)
        if occursin("/v2/es/country?", url)
            return FX(200, read_fixture("countries_sample_es.json"))
        end
        return FX(200, read_fixture("observations_with_aggregate.json"))
    end)
    # In Spanish the aggregate region is labelled "Agregados"; its id stays "NA".
    df = WBData.data("SP.POP.TOTL"; date = 2020, language = "es", cache = false)
    @test df.iso3c == ["USA"]
    WBData.clear_fetcher!()
    WBData.clear_cache!()
end

@testset "search_indicators: topic and source ids match exactly" begin
    WBData.clear_cache!()
    WBData.set_fetcher!(_ -> FX(200, read_fixture("indicators_topics.json")))
    ids(df) = sort(df.indicator_id)
    # Topic 1 is not topic 10, 11 or 14.
    @test ids(WBData.search_indicators(""; topic = 1)) == ["A.TOPIC1"]
    @test ids(WBData.search_indicators(""; topic = "1")) == ["A.TOPIC1"]
    @test ids(WBData.search_indicators(""; topic = 4)) == ["D.TOPIC4"]
    @test ids(WBData.search_indicators(""; topic = 14)) == ["D.TOPIC4", "E.TOPIC14"]
    @test ids(WBData.search_indicators(""; topic = "Poverty")) == ["B.TOPIC11"]
    # Source 2 is not "… (ICP) 2005".
    @test ids(WBData.search_indicators(""; source = 2)) == ["A.TOPIC1", "B.TOPIC11"]
    @test ids(WBData.search_indicators(""; source = "ICP")) == ["C.TOPIC10"]
    WBData.clear_fetcher!()
    WBData.clear_cache!()
end

@testset "metadata tables are handed out as copies" begin
    WBData.clear_cache!()
    WBData.set_fetcher!(_ -> FX(200, read_fixture("countries_sample.json")))
    c1 = WBData.countries()          # cache miss
    empty!(c1)
    c2 = WBData.countries()          # cache hit
    @test nrow(c2) == 3
    empty!(c2)
    @test nrow(WBData.countries()) == 3
    WBData.clear_fetcher!()
    WBData.clear_cache!()
end

@testset "integer date follows freq" begin
    @test WBData.format_date(2020, :quarterly) == "2020Q1:2020Q4"
    @test WBData.format_date(2020, :monthly) == "2020M01:2020M12"
    @test WBData.format_date(2020, :annual) == "2020"
end

@testset "only transport failures are retried" begin
    saved = WBData._BACKOFF_BASE[]
    WBData._BACKOFF_BASE[] = 0.0
    try
        n = Ref(0)
        WBData.set_fetcher!(_ -> (n[] += 1; throw(InterruptException())))
        @test_throws InterruptException WBData.http_get_page("http://x/")
        @test n[] == 1
        n[] = 0
        WBData.set_fetcher!(_ -> (n[] += 1; throw(ArgumentError("bad url"))))
        @test_throws ArgumentError WBData.http_get_page("http://x/")
        @test n[] == 1
        n[] = 0
        WBData.set_fetcher!(_ -> (n[] += 1; throw(Base.IOError("connection reset", 0))))
        @test_throws WBData.WBNetworkError WBData.http_get_page("http://x/")
        @test n[] == 3
    finally
        WBData._BACKOFF_BASE[] = saved
        WBData.clear_fetcher!()
    end
end

@testset "transient statuses are retried, client errors are not" begin
    saved = WBData._BACKOFF_BASE[]
    WBData._BACKOFF_BASE[] = 0.0
    try
        # 429 (too many requests) twice, then success.
        n = Ref(0)
        WBData.set_fetcher!(_ -> (n[] += 1;
            n[] < 3 ? FX(429, "") : FX(200, read_fixture("indicators_sample.json"))))
        meta, rows = WBData.http_get_page("http://x/")
        @test n[] == 3
        @test length(rows) == 2
        # 408 (request timeout) every time: the attempts run out.
        n[] = 0
        WBData.set_fetcher!(_ -> (n[] += 1; FX(408, "")))
        err = try
            WBData.http_get_page("http://x/")
        catch e
            e
        end
        @test err isa WBData.WBNetworkError
        @test err.attempt == 3
        @test n[] == 3
        # Any other 4xx is the caller's mistake: one attempt.
        n[] = 0
        WBData.set_fetcher!(_ -> (n[] += 1; FX(400, "")))
        @test_throws WBData.WBAPIError WBData.http_get_page("http://x/")
        @test n[] == 1
    finally
        WBData._BACKOFF_BASE[] = saved
        WBData.clear_fetcher!()
    end
end

@testset "WBNotFound names what the API can vouch for" begin
    # Code 120 on a data URL: the API does not say whether the country or the
    # indicator is wrong, so both are reported.
    WBData.set_fetcher!(_ -> FX(200, read_fixture("error_invalid.json")))
    err = try
        WBData.http_get_page("https://api.worldbank.org/v2/en/country/UK/indicator/SP.POP.TOTL")
    catch e
        e
    end
    @test err isa WBData.WBNotFound
    @test err.resource == "country or indicator"
    @test err.id == "UK/SP.POP.TOTL"
    # Code 175: the indicator was deleted or archived.
    WBData.set_fetcher!(_ -> FX(200, read_fixture("error_archived.json")))
    err = try
        WBData.http_get_page("https://api.worldbank.org/v2/en/country/all/indicator/CC.EST")
    catch e
        e
    end
    @test err isa WBData.WBNotFound
    @test err.resource == "indicator"
    @test err.id == "CC.EST"
    WBData.clear_fetcher!()
end

@testset "failures inside tasks surface as WBError" begin
    WBData.clear_cache!()
    WBData.set_fetcher!(function(url)
        if occursin("/v2/en/country?", url)
            return FX(200, read_fixture("countries_sample.json"))
        elseif occursin("/indicator/NOPE", url)
            return FX(200, read_fixture("error_invalid.json"))
        end
        return FX(200, read_fixture("observations_sample.json"))
    end)
    err = try
        WBData.data(["SP.POP.TOTL", "NOPE"]; country = :all, cache = false)
    catch e
        e
    end
    @test err isa WBData.WBNotFound
    # A failing page arrives as WBPageError itself, not inside a CompositeException.
    WBData.set_fetcher!(function(url)
        m = match(r"[?&]page=(\d+)", url)
        page = m === nothing ? 1 : parse(Int, m.captures[1])
        page == 2 && return FX(200, "not-json")
        return FX(200, make_page(page, 3, 10; offset = (page - 1) * 10))
    end)
    err = try
        WBData.paginated_get("http://x/"; per_page = 10)
    catch e
        e
    end
    @test err isa WBData.WBPageError
    @test err.page == 2
    WBData.clear_fetcher!()
    WBData.clear_cache!()
end

@testset "empty result has the same schema" begin
    WBData.clear_cache!()
    none = Ref(false)
    WBData.set_fetcher!(function(url)
        if occursin("/v2/en/country?", url)
            return FX(200, read_fixture("countries_sample.json"))
        end
        return FX(200, read_fixture(none[] ? "observations_none.json" :
                                             "observations_sample.json"))
    end)
    schema(df) = [n => eltype(c) for (n, c) in pairs(eachcol(df))]
    full = WBData.data("SP.POP.TOTL"; country = ["USA", "FRA"], date = 2020:2021,
                       cache = false)
    fullw = WBData.data("SP.POP.TOTL"; country = ["USA", "FRA"], date = 2020:2021,
                        wide = true, cache = false)
    none[] = true
    empty = WBData.data("SP.POP.TOTL"; country = ["USA", "FRA"], date = 1900,
                        cache = false)
    emptyw = WBData.data("SP.POP.TOTL"; country = ["USA", "FRA"], date = 1900,
                         wide = true, cache = false)
    @test nrow(empty) == 0
    @test schema(empty) == schema(full)
    @test nrow(emptyw) == 0
    @test schema(emptyw) == schema(fullw)
    # With no rows the date column type follows `freq`.
    emptyq = WBData.data("SP.POP.TOTL"; country = "USA", date = 1900,
                         freq = :quarterly, cache = false)
    @test eltype(emptyq.date) == Union{Missing, Date}
    WBData.clear_fetcher!()
    WBData.clear_cache!()
end

@testset "labels from the API are trimmed" begin
    json = JSON3.read("""[{"id":"ZAF","iso2Code":"ZA","name":"South Africa ",
        "region":{"id":"SSF","iso2code":"ZG","value":"Sub-Saharan Africa "}}]""")
    cdf = WBData.parse_countries(json)
    @test cdf.region == ["Sub-Saharan Africa"]
    @test cdf.country == ["South Africa"]
end
