# Lightweight stand-in for HTTP.Response used by the injected fetcher.
struct FakeResponse
    status::Int
    body::String
end

@testset "http/response handling" begin
    # Successful single page.
    WBData.set_fetcher!(_ -> FakeResponse(200, read_fixture("indicators_sample.json")))
    meta, data = WBData.http_get_page("https://api.worldbank.org/v2/en/indicator")
    @test meta.pages == 1
    @test length(data) == 2
    WBData.clear_fetcher!()

    # Error-in-200 with WB code 120 ("Invalid value") surfaces as WBNotFound,
    # carrying the offending resource id parsed from the URL.
    WBData.set_fetcher!(_ -> FakeResponse(200, read_fixture("error_invalid.json")))
    err = nothing
    try
        WBData.http_get_page("https://api.worldbank.org/v2/en/country/all/indicator/BAD")
    catch e
        err = e
    end
    @test err isa WBData.WBNotFound
    @test err.id == "BAD"
    @test err.resource == "indicator"
    WBData.clear_fetcher!()

    # 4xx fails fast (no retry).
    calls = Ref(0)
    WBData.set_fetcher!(_ -> (calls[] += 1; FakeResponse(404, "")))
    @test_throws WBData.WBAPIError WBData.http_get_page("https://api.worldbank.org/v2/en/x")
    @test calls[] == 1
    WBData.clear_fetcher!()

    # Malformed JSON yields a parse error.
    WBData.set_fetcher!(_ -> FakeResponse(200, "not-json"))
    @test_throws WBData.WBParseError WBData.http_get_page("https://api.worldbank.org/v2/en/x")
    WBData.clear_fetcher!()
end
