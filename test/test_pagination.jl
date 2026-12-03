struct FakeResp
    status::Int
    body::String
end

# Build a JSON page with `n_rows` synthetic rows and metadata declaring
# `total_pages` total pages and the requested page number `page`.
function make_page(page::Int, total_pages::Int, n_rows::Int; offset::Int = 0)
    rows = ["{\"id\":\"row$(offset + i)\"}" for i in 1:n_rows]
    rows_json = "[" * join(rows, ",") * "]"
    meta = "{\"page\":$page,\"pages\":$total_pages,\"per_page\":$n_rows,\"total\":$(total_pages * n_rows)}"
    return "[$meta,$rows_json]"
end

# Returns a fetcher that interprets the URL's `page=` query parameter and
# replies with the appropriate fixture.
function make_paged_fetcher(total_pages::Int, per_page::Int)
    return function(url)
        m = match(r"[?&]page=(\d+)", url)
        page = m === nothing ? 1 : parse(Int, m.captures[1])
        offset = (page - 1) * per_page
        return FakeResp(200, make_page(page, total_pages, per_page; offset = offset))
    end
end

@testset "pagination" begin
    # 1 page.
    WBData.set_fetcher!(make_paged_fetcher(1, 5))
    rows1, _ = WBData.paginated_get("http://x/")
    @test length(rows1) == 5
    @test WBData.paginated_get_data("http://x/") == rows1
    WBData.clear_fetcher!()

    # 5 pages.
    WBData.set_fetcher!(make_paged_fetcher(5, 10))
    rows, _ = WBData.paginated_get("http://x/"; per_page = 10)
    @test length(rows) == 50
    @test rows[1][:id] == "row1"
    @test rows[end][:id] == "row50"
    WBData.clear_fetcher!()

    # 11 pages × 10K rows = 110K rows, in order.
    WBData.set_fetcher!(make_paged_fetcher(11, 10_000))
    rows, _ = WBData.paginated_get("http://x/"; per_page = 10_000)
    @test length(rows) == 110_000
    @test rows[1][:id] == "row1"
    @test rows[end][:id] == "row110000"
    WBData.clear_fetcher!()

    # Error on page 3 propagates as WBPageError carrying the failing page #.
    WBData.set_fetcher!(function(url)
        m = match(r"[?&]page=(\d+)", url)
        page = m === nothing ? 1 : parse(Int, m.captures[1])
        if page == 3
            return FakeResp(200, "not-json")
        end
        return FakeResp(200, make_page(page, 5, 10; offset = (page - 1) * 10))
    end)
    err = nothing
    try
        WBData.paginated_get("http://x/"; per_page = 10)
    catch e
        err = e
    end
    @test err !== nothing
    # @sync wraps task-thrown exceptions in CompositeException; tasks that
    # threw can themselves be TaskFailedException. Unwrap until we hit ours.
    function unwrap_to_page_error(e)
        while true
            if e isa CompositeException
                e = e.exceptions[1]
            elseif e isa TaskFailedException
                e = e.task.exception
            else
                return e
            end
        end
    end
    flat = unwrap_to_page_error(err)
    @test flat isa WBData.WBPageError
    @test flat.page == 3
    WBData.clear_fetcher!()
end
