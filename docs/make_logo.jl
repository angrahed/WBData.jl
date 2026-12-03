# Writes docs/src/assets/logo.svg. Run from the repository root:  julia docs/make_logo.jl
#
# A globe whose parallels run on to the right as the rules of a table. Seen from above the
# equator, a parallel at latitude φ is a straight chord at height r·sin φ, so parallels at
# sin φ = ±1/3 cut the globe into three rows of equal height. Each row is a country, and its
# bars are that country's values of an indicator, one bar per year. The colours are Julia's.
using Printf

const BLUE, PALE = "#4063D8", "#E4EAFB"
const SERIES = (("#CB3C33", (0.42, 0.58, 0.74, 1.0)),     # each row's colour and its bars' heights,
                ("#389826", (0.95, 0.72, 0.80, 0.58)),    # as shares of the tallest bar a row has room for
                ("#9558B2", (0.36, 0.62, 0.50, 0.86)))
const CX, CY, R = 168, 256, 140          # the globe's centre and radius, in a 512 × 512 box
const MERIDIANS = (-36, 4, 44)           # longitudes drawn, in degrees from the centre of the view
const RIGHT = 490                        # where the table's rules end
const BAR, GAP = 32, 9                   # bar width and the space between bars
const LINE, RIM = 7, 16                  # stroke widths: meridians and rules, and the globe's rim

f(x) = @sprintf("%.1f", x)

function logo()
    io = IOBuffer()
    println(io, """<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 512 512" role="img" aria-labelledby="title desc">""")
    println(io, """  <title id="title">WBData.jl</title>""")
    println(io, """  <desc id="desc">A globe whose parallels run on to the right as the rules of a table. Each row of """ *
                """the table is a country and holds that country's series of an indicator, one bar per year: data """ *
                """from the World Bank, fetched by country and year into a table.</desc>""")
    println(io, """  <!-- Written by docs/make_logo.jl; change the numbers there. -->""")

    println(io, """  <!-- The globe. -->""")
    println(io, """  <circle cx="$CX" cy="$CY" r="$R" fill="$PALE"/>""")
    println(io, """  <g fill="none" stroke="$BLUE" stroke-width="$LINE">""")
    for lon in MERIDIANS     # the near half of each meridian, an ellipse of half-width r·|sin λ|
        rx = R * sind(lon)
        println(io, """    <path d="M$CX $(CY - R)A$(f(abs(rx))) $R 0 0 $(rx > 0 ? 1 : 0) $CX $(CY + R)"/>""")
    end
    println(io, "  </g>")

    println(io, """  <!-- Parallels, which become the table's rules, and the table's top and bottom. -->""")
    rules = String[]
    for s in (-1, 1)
        y = CY + s * R / 3
        push!(rules, "M$(f(CX - R * sqrt(8) / 3)) $(f(y))H$RIGHT")
        push!(rules, "M$CX $(CY + s * R)H$RIGHT")
    end
    println(io, """  <path d="$(join(rules, " "))" stroke="$BLUE" stroke-width="$LINE" stroke-linecap="round"/>""")
    println(io, """  <circle cx="$CX" cy="$CY" r="$R" fill="none" stroke="$BLUE" stroke-width="$RIM"/>""")

    println(io, """  <!-- One row per country: an indicator by year. -->""")
    row = 2R / 3
    tallest = row - LINE - 8 - 10            # bars stand 8 above their rule and stop 10 below the next
    x0 = RIGHT - 4BAR - 3GAP
    for (i, (colour, heights)) in enumerate(SERIES)
        base = CY - R + i * row - LINE / 2 - 8
        println(io, """  <g fill="$colour">""")
        for (k, h) in enumerate(heights)
            println(io, """    <rect x="$(x0 + (k - 1) * (BAR + GAP))" y="$(f(base - h * tallest))" width="$BAR" """ *
                        """height="$(f(h * tallest))" rx="5"/>""")
        end
        println(io, "  </g>")
    end
    println(io, "</svg>")
    return String(take!(io))
end

write(joinpath(@__DIR__, "src", "assets", "logo.svg"), logo())
