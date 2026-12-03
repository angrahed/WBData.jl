format_date(::Nothing, ::Symbol) = nothing
format_date(d::Integer, freq::Symbol) =
    freq === :annual ? string(d) : _range_str(d, d, freq)
format_date(d::UnitRange, freq::Symbol) =
    freq === :annual ? string(first(d), ":", last(d)) :
                       _range_str(first(d), last(d), freq)
format_date(d::Tuple, freq::Symbol) =
    freq === :annual ? string(d[1], ":", d[2]) :
                       _range_str(d[1], d[2], freq)
format_date(d::Date, freq::Symbol) = _stamp(d, freq)
format_date(d::Tuple{Date, Date}, freq::Symbol) = format_date_range(d[1], d[2], freq)

# Backwards-compat single-arg form: assume annual.
format_date(::Nothing) = nothing
format_date(d::Integer) = string(d)
format_date(d::UnitRange) = string(first(d), ":", last(d))
format_date(d::Tuple) = string(d[1], ":", d[2])
format_date(d::Date) = Dates.format(d, dateformat"yyyy")

function _stamp(d::Date, freq::Symbol)
    if freq === :quarterly
        return _qstr(d)
    elseif freq === :monthly
        return _mstr(d)
    else
        return string(year(d))
    end
end

# Build a `start:end` range stamp from two integer years at the requested
# frequency: 2010 → 2010Q1, 2010 → 2010M01.
function _range_str(start_year::Integer, end_year::Integer, freq::Symbol)
    if freq === :quarterly
        return string(start_year, "Q1:", end_year, "Q4")
    elseif freq === :monthly
        return string(start_year, "M01:", end_year, "M12")
    else
        return string(start_year, ":", end_year)
    end
end

function format_date_range(start::Date, stop::Date, freq::Symbol)
    return string(_stamp(start, freq), ":", _stamp(stop, freq))
end

_qstr(d::Date) = string(year(d), "Q", div(month(d) - 1, 3) + 1)
_mstr(d::Date) = string(year(d), "M", lpad(month(d), 2, '0'))
