struct ER
    status::Int
    body::String
end

@testset "errors" begin
    # Show methods don't crash.
    e1 = WBData.WBAPIError("120", "Invalid value", "http://x")
    @test occursin("WBAPIError", sprint(showerror, e1))
    e2 = WBData.WBNotFound("indicator", "BAD")
    @test occursin("WBNotFound", sprint(showerror, e2))
    e3 = WBData.WBNetworkError(ErrorException("boom"), "http://x", 3)
    @test occursin("WBNetworkError", sprint(showerror, e3))
    e4 = WBData.WBParseError("bad", "http://x")
    @test occursin("WBParseError", sprint(showerror, e4))

    # 5xx triggers retry then surfaces a WBNetworkError. Shrink backoff so
    # tests don't burn time exponentially.
    saved = WBData._BACKOFF_BASE[]
    WBData._BACKOFF_BASE[] = 0.0
    try
        n = Ref(0)
        WBData.set_fetcher!(function(_)
            n[] += 1
            ER(503, "")
        end)
        @test_throws WBData.WBNetworkError WBData.http_get_page("http://x/")
        @test n[] == 3
    finally
        WBData._BACKOFF_BASE[] = saved
        WBData.clear_fetcher!()
    end
end
