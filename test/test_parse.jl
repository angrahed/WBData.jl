@testset "parse" begin
    json = JSON3.read(read_fixture("indicators_sample.json"))
    rows = json[2]
    df = WBData.parse_indicators(rows)
    @test names(df) ⊇ ["indicator_id", "indicator", "source_id", "source_note", "topics"]
    @test df[1, :indicator_id] == "SP.POP.TOTL"
    @test df[1, :indicator]   == "Population, total"
    @test occursin("Climate Change", df[1, :topics])
    @test df[2, :indicator_id] == "NY.GDP.MKTP.CD"

    cjson = JSON3.read(read_fixture("countries_sample.json"))
    cdf = WBData.parse_countries(cjson[2])
    @test cdf[cdf.iso3c .== "USA", :region][1] == "North America"
    @test cdf[cdf.iso3c .== "WLD", :region][1] == "Aggregates"
    @test cdf[cdf.iso3c .== "FRA", :longitude][1] ≈ 2.35097

    ojson = JSON3.read(read_fixture("observations_sample.json"))
    odf = WBData.parse_observations(ojson[2]; last_updated = "2024-09-19")
    @test nrow(odf) == 4
    @test odf[1, :indicator_id] == "SP.POP.TOTL"
    @test odf[1, :iso3c] == "USA"
    @test odf[1, :value] == 331501080
    @test "country_id" in names(odf)
    @test "last_updated" in names(odf)
    @test all(odf.last_updated .== "2024-09-19")
end

@testset "parse_date" begin
    @test WBData.parse_date("2020") == (2020, :annual)
    @test WBData.parse_date("2020Q1") == (Date(2020, 1, 1), :quarterly)
    @test WBData.parse_date("2020Q4") == (Date(2020, 10, 1), :quarterly)
    @test WBData.parse_date("2020M03") == (Date(2020, 3, 1), :monthly)
    # Robust: empty / null / garbage do not throw; they return missing.
    @test isequal(WBData.parse_date(""), (missing, :unknown))
    @test isequal(WBData.parse_date("null"), (missing, :unknown))
    @test isequal(WBData.parse_date("not-a-date"), (missing, :unknown))
    @test isequal(WBData.parse_date("2020Q9"), (missing, :unknown))
end
