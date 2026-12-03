@testset "utils" begin
    @test WBData.format_date(2020) == "2020"
    @test WBData.format_date(2020:2023) == "2020:2023"
    @test WBData.format_date((2010, 2020)) == "2010:2020"
    @test WBData.format_date(nothing) === nothing

    @test WBData.format_date_range(Date(2020,1,1), Date(2021,12,31), :quarterly) == "2020Q1:2021Q4"
    @test WBData.format_date_range(Date(2020,3,1), Date(2020,6,1), :monthly) == "2020M03:2020M06"
end
