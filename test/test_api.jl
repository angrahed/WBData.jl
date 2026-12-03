@testset "api/url builder" begin
    url = WBData.build_url("country/all/indicator/SP.POP.TOTL"; query = Dict("date" => "2020:2021"), language = "en")
    @test occursin("/v2/en/country/all/indicator/SP.POP.TOTL", url)
    @test occursin("format=json", url)
    @test occursin("date=2020%3A2021", url)

    # Path leading slashes are stripped.
    url2 = WBData.build_url("/country"; language = "es")
    @test occursin("/v2/es/country", url2)
    @test !occursin("/v2/es//country", url2)
end
